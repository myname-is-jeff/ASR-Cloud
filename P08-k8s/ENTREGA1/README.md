# 🧪 ENTREGA 1 · Autoescalado validado con k6 (HPA + Cluster Autoscaler + NAP)

Todos los manifiestos de esta carpeta se aplican tal cual, sin sustituir nada:

```bash
kubectl apply -f ENTREGA1/
```

> `kubectl apply -f <carpeta>` solo procesa los `.yaml`/`.json` de la carpeta (no entra en
> subcarpetas ni lee `test-script.js`), por eso el script de k6 va también copiado dentro
> de `k6-configmap.yaml`.

## 📂 Ficheros

| Fichero | Qué es |
|---|---|
| `redis-deployment.yaml`, `redis-service.yaml` | Redis (1 réplica) + Service `ClusterIP` |
| `app-deployment.yaml` | App Flask de la P07 (imagen `asr-flask:v1` en Artifact Registry, `requests.cpu: 200m`) |
| `app-service.yaml` | Service `LoadBalancer` restringido con `loadBalancerSourceRanges` a nuestra IP |
| `app-hpa.yaml` | `HorizontalPodAutoscaler` (`autoscaling/v2`): 2–12 réplicas al 50 % de CPU |
| `test-script.js` | Escenario k6: rampa a 150 VUs, 4 min de pico, bajada |
| `k6-configmap.yaml` | ConfigMap `k6-test-script` con el script anterior |
| `k6-job.yaml` | Job `k6-load-test` con la imagen oficial `grafana/k6` |
| `evidencias/` | Salidas y capturas para el informe |

## ▶️ Pasos (desde la carpeta `P08-k8s`, en la VM)

```bash
source 00-cluster/config.env

# 1) Clúster seguro + imagen v1 (solo la primera vez)
bash 00-cluster/crear-cluster.sh
bash 00-cluster/endurecer-firewall.sh

# 2) App Flask + Redis (sin el Job todavía, para comprobar que funciona)
kubectl apply -f ENTREGA1/redis-deployment.yaml -f ENTREGA1/redis-service.yaml \
              -f ENTREGA1/app-deployment.yaml -f ENTREGA1/app-service.yaml
kubectl rollout status deployment/asr-flask
kubectl get svc asr-flask -w            # esperar EXTERNAL-IP, Ctrl+C
export APP_IP=$(kubectl get svc asr-flask -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
curl -X POST http://$APP_IP/ -H "Content-Type: application/json" -d '{"name": "Alice"}'
curl http://$APP_IP/

# 3) HPA
kubectl apply -f ENTREGA1/app-hpa.yaml
kubectl get hpa asr-flask               # TARGETS debe mostrar un % (no <unknown>) al cabo de ~1 min

# 4) Foto "antes" (captura): pods, nodos y HPA en reposo
kubectl get hpa,pods -o wide; kubectl get nodes

# 5) Prueba de carga. En OTRA terminal dejá corriendo el observador:
watch -n 5 'kubectl get hpa asr-flask; echo; kubectl top pods -l app=asr-flask; echo; kubectl get nodes; echo; kubectl get pods -l app=asr-flask -o wide | grep -c Running'
#   y en la primera:
kubectl apply -f ENTREGA1/k6-configmap.yaml -f ENTREGA1/k6-job.yaml

# 6) Resultado del test (cuando el Job termine, ~7 min)
kubectl wait --for=condition=complete job/k6-load-test --timeout=15m
kubectl logs job/k6-load-test | tee ENTREGA1/evidencias/k6-resultado.txt

# 7) Eventos de escalado (pods y nodos) para el informe
kubectl describe hpa asr-flask | tee ENTREGA1/evidencias/hpa-describe.txt
kubectl get events --sort-by=.lastTimestamp | grep -Ei 'scaled|TriggeredScaleUp|ScaleDown|NodeAutoprovisioning' \
  | tee ENTREGA1/evidencias/eventos-autoescalado.txt
gcloud container node-pools list --cluster $CLUSTER_NAME --zone $ZONE   # ¿apareció un nap-* ?

# 8) Ver cómo vuelve a bajar (HPA en ~1-2 min; nodos en ~10 min con optimize-utilization)
kubectl get hpa asr-flask -w

# 9) Evidencia de seguridad
bash 00-cluster/verificar-seguridad.sh | tee ENTREGA1/evidencias/seguridad.txt
```

### 🧹 Liberación de recursos de esta entrega

El clúster se reutiliza en la ENTREGA2 y la ENTREGA3, así que aquí solo borramos lo
desplegado (a partir de la ENTREGA2 la app la gestiona ArgoCD desde Git):

```bash
kubectl delete -f ENTREGA1/
```

Al terminar las 3 entregas: `bash 00-cluster/limpiar.sh --con-registry`.

## ❓ ¿Tendría sentido aplicar también un HPA a Redis?

**No, tal y como está desplegado.** El HPA escala *horizontalmente* creando réplicas idénticas
e independientes, y eso solo funciona con pods *stateless* como `asr-flask`, que no guardan
nada y pueden atender cualquier petición. Redis aquí es *stateful*: los estudiantes viven en
la memoria de **un único pod**. Si el HPA creara un segundo pod de Redis:

- Cada réplica tendría **su propio conjunto de datos** (no se replican entre sí): el Service
  `redis` repartiría las conexiones y la app vería listas distintas según el pod que le toque,
  y las altas se perderían "a medias".
- Al reducir réplicas, el HPA borraría pods **con datos dentro** (no hay volumen persistente).
- Además, en esta prueba Redis no es el cuello de botella: un `LRANGE` sobre una lista corta
  apenas consume CPU, la que se satura es la app (gunicorn + Flask).

Para escalar Redis de verdad haría falta otra arquitectura: un `StatefulSet` con réplicas de
solo lectura (replicación maestro–réplica + Sentinel) o Redis Cluster (*sharding*), o
directamente un servicio gestionado como **Memorystore**. Si lo que falta es capacidad en el
único nodo de Redis, lo razonable es escalarlo **verticalmente** (más CPU/memoria, o un VPA),
no horizontalmente con un HPA.
