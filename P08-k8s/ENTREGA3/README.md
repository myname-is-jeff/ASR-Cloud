# 🕸️ ENTREGA 3 · Canary release 90/10 con Istio

## 📂 Ficheros

| Fichero | Qué es |
|---|---|
| `firewall-istio.sh` | Regla `tcp:15017` desde el rango del plano de control (nodos privados) |
| `istio-gateway-values.yaml` | Values de Helm: `LoadBalancer` del ingress gateway restringido a nuestra IP |
| `app-v2/` | Código de la `v2` (copia del enunciado) para construir `asr-flask:v2` |
| `app-k8s/app-deployment-v1.yaml`, `app-deployment-v2.yaml` | Manifiestos `v1` y `v2` (label `version`). Se copian a [`../gitops/`](../gitops) y ArgoCD los despliega |
| `istio/01-gateway.yaml` | `Gateway` + `VirtualService` simple (paso 4) |
| `istio/02-destination-rule.yaml` | `DestinationRule` con los *subsets* `v1` y `v2` |
| `istio/03-virtual-service-canary.yaml` | `VirtualService` con el reparto 90/10 |
| `contar-versiones.sh` | Lanza 100 peticiones y cuenta cuántas atiende cada versión |

## ▶️ Pasos (desde la carpeta `P08-k8s`, en la VM)

```bash
source 00-cluster/config.env

# 1) Instalar Istio con Helm (la regla de firewall va ANTES: sin ella el gateway no arranca,
#    porque su pod necesita la inyección y el webhook de istiod daría timeout)
bash ENTREGA3/firewall-istio.sh
# Istio ya no publica sus charts en istio-release.storage.googleapis.com (devuelve 403):
# desde 2026 están como artefactos OCI en ghcr.io/istio/release/charts (no hace falta "helm repo add").
# Ver https://istio.io/latest/blog/2026/retirement-of-gcp/
kubectl create namespace istio-system
helm install istio-base oci://ghcr.io/istio/release/charts/base -n istio-system --wait
helm install istiod oci://ghcr.io/istio/release/charts/istiod -n istio-system --wait
helm install istio-ingressgateway oci://ghcr.io/istio/release/charts/gateway -n istio-system -f ENTREGA3/istio-gateway-values.yaml --wait
kubectl get pods,svc -n istio-system                 # Running + EXTERNAL-IP  → captura

# 2) Inyección automática de sidecars en el namespace de la app.
#    Borramos los pods (sin tocar el Deployment) para que se recreen con el sidecar:
#    así no hay cambio en el spec y ArgoCD no lo ve como desviación.
kubectl label namespace default istio-injection=enabled
kubectl delete pod -l 'app in (asr-flask,redis)'
kubectl get pods                                     # READY 2/2 (app + istio-proxy)  → captura

# 3) v2: construir la imagen y desplegar v1 + v2 con un push (ArgoCD)
docker build --platform linux/amd64 -t $APP_IMAGE_V2 ENTREGA3/app-v2
docker push $APP_IMAGE_V2
git rm -q gitops/app-deployment.yaml
cp ENTREGA3/app-k8s/app-deployment-v*.yaml gitops/
git add gitops && git commit -m "P08 E3: asr-flask v1 + v2 (canary) con label version" && git push
kubectl get pods -l app=asr-flask -L version -w      # 2 pods v1 + 1 pod v2 (asr-flask antiguo se borra por prune)

#    Sin reglas de Istio, el Service reparte "a lo que salga" (≈ 2/3 v1, 1/3 v2 por nº de pods):
export APP_IP=$(kubectl get svc asr-flask -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
bash ENTREGA3/contar-versiones.sh $APP_IP | tee ENTREGA3/evidencias/reparto-service-sin-istio.txt

# 4) Exponer la app por el Gateway de Istio
kubectl apply -f ENTREGA3/istio/01-gateway.yaml
export GATEWAY_IP=$(kubectl get svc istio-ingressgateway -n istio-system -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
curl -i http://$GATEWAY_IP/                          # responde (cabecera server: istio-envoy)

# 5) Canary 90/10
kubectl apply -f ENTREGA3/istio/02-destination-rule.yaml -f ENTREGA3/istio/03-virtual-service-canary.yaml
kubectl get gateway,destinationrule,virtualservice
bash ENTREGA3/contar-versiones.sh $GATEWAY_IP 100 | tee ENTREGA3/evidencias/reparto-canary.txt
bash ENTREGA3/contar-versiones.sh $APP_IP 100     | tee ENTREGA3/evidencias/reparto-lb-asr-flask.txt   # pregunta 4

# 6) Datos compartidos v1/v2 (pregunta 5): ver PRUEBAS.md del enunciado (port-forward a cada versión)
kubectl port-forward $(kubectl get pod -l app=asr-flask,version=v1 -o name | head -1) 8081:8080 &
kubectl port-forward $(kubectl get pod -l app=asr-flask,version=v2 -o name | head -1) 8082:8080 &
curl -X POST localhost:8081/reset -H "Content-Type: application/json" -d '{"name": "Alice"}'
curl -X POST localhost:8082/ -H "Content-Type: application/json" -d '{"name": "Bob", "email": "bob@example.com", "curso": 2}'
echo "--- v1 ve:"; curl -s localhost:8081/; echo "--- v2 ve:"; curl -s localhost:8082/
kill %1 %2

# 7) Evidencia de seguridad
bash 00-cluster/verificar-seguridad.sh | tee ENTREGA3/evidencias/seguridad.txt
```

## ❓ Pregunta 4 · ¿Se respeta el 90/10 entrando por el `LoadBalancer` `asr-flask`?

**No.** Las reglas de Istio (`VirtualService` + `DestinationRule`) las aplica el **Envoy que
envía la petición** (el del lado cliente), no el que la recibe. Por el Gateway, ese Envoy es
el *ingress gateway*: él elige el *subset* según los pesos y manda el 90 % a pods `v1` y el
10 % a pods `v2`. En cambio, el `LoadBalancer` de `asr-flask` lleva el tráfico de un cliente
externo (sin Envoy) a los nodos, y ahí `kube-proxy` reparte entre **todos** los pods que
cumplen el selector `app: asr-flask`, sin mirar la versión: el reparto sale proporcional al
número de pods (con 2 `v1` y 1 `v2`, ≈ 67/33). El sidecar del pod destino solo intercepta el
tráfico entrante y ya no puede decidir a qué versión iba. Además, nuestro `VirtualService`
está asociado solo a `gateways: [asr-gateway]`, así que ni siquiera aplicaría al tráfico
interno de la malla (para eso habría que añadir `mesh`). Por eso, en un *canary* real, el
`Service` `asr-flask` no debería exponerse como `LoadBalancer`: toda la entrada debe pasar
por el Gateway.

## ❓ Pregunta 5 · Dos versiones, un mismo Redis

- **La `v2` ve a todos bien:** lee los estudiantes como JSON y, si un elemento no es JSON (los
  que dio de alta la `v1`, que son solo el nombre), lo convierte en `{"name": ...}`. Es
  *compatible hacia atrás*.
- **La `v1` ve datos "raros":** devuelve el `LRANGE` tal cual, así que los estudiantes creados
  por la `v2` le aparecen como el texto JSON entero (`"{\"name\": \"Bob\", \"email\": ...}"`)
  en vez de un nombre. La `v1` **no** es compatible con el formato nuevo.

Implicaciones durante un *canary*:

1. Las dos versiones **escriben a la vez** en el mismo almacén: aunque la `v2` solo reciba el
   10 % del tráfico, sus datos los lee el 90 % que va a la `v1`, así que el error "se escapa"
   del canary y afecta a casi todos los usuarios.
2. Un mismo usuario puede ver respuestas distintas en peticiones seguidas (cada una cae en una
   versión), salvo que se use afinidad (p. ej. *subset* por cabecera o cookie).
3. El **rollback no es limpio**: si quitamos la `v2`, los datos que escribió siguen en Redis en
   formato nuevo y la `v1` los seguirá mostrando mal.

Por eso los cambios de formato se hacen en fases (*expand / contract*): primero se despliega
una versión que **sepa leer los dos formatos** (como hace la `v2` con los antiguos), y solo
cuando todas las réplicas toleran el formato nuevo se empieza a **escribir** en él; también
ayuda versionar los datos (campo `schema_version`) o usar claves distintas durante la
transición.

## 🧹 Limpieza

```bash
kubectl delete -f ENTREGA3/istio/
helm uninstall istio-ingressgateway -n istio-system   # orden inverso a la instalación
helm uninstall istiod -n istio-system
helm uninstall istio-base -n istio-system
kubectl get crd -o name | grep 'istio.io' | xargs -r kubectl delete
kubectl delete namespace istio-system
kubectl label namespace default istio-injection-
kubectl delete pod -l 'app in (asr-flask,redis)'     # recrear sin sidecar
gcloud compute firewall-rules delete allow-master-to-istiod-$CLUSTER_NAME --quiet
# Fin de la práctica:  bash 00-cluster/limpiar.sh --con-registry
```
