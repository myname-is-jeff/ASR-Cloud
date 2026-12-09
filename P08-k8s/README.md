# P08 · Extendiendo Kubernetes — herramientas del ecosistema

Enunciado: [08-k8s-Entrega](https://github.com/AgustinICAI/asr-cloud-26/tree/main/08-k8s-Entrega)

Las tres entregas comparten un único clúster GKE (`asr-k8s-p08`, `europe-southwest1-b`):

| | Entrega | Carpeta |
|---|---|---|
| 0 | Clúster seguro + imagen `asr-flask:v1` | [`00-cluster/`](00-cluster) |
| 1 | Autoescalado (HPA + CA + NAP) validado con k6 | [`ENTREGA1/`](ENTREGA1) |
| 2 | GitOps con ArgoCD (autosync + self-heal + webhook) | [`ENTREGA2/`](ENTREGA2) · [`gitops/`](gitops) |
| 3 | Canary 90/10 con Istio | [`ENTREGA3/`](ENTREGA3) |

## 🔒 Requisitos de seguridad comunes → dónde se cumplen

| Requisito | Cómo | Dónde |
|---|---|---|
| 1. Nodos con IP privada + Cloud NAT | `--enable-private-nodes` + Cloud Router/NAT | `00-cluster/crear-cluster.sh` |
| 2. API server solo desde nuestra IP | `--enable-master-authorized-networks --master-authorized-networks MI_IP/32` | `00-cluster/crear-cluster.sh` |
| 3. `LoadBalancer` restringidos | `loadBalancerSourceRanges` en `asr-flask`, `argocd-server` (+ IPs de webhooks de GitHub) e `istio-ingressgateway` | `ENTREGA1/app-service.yaml`, `gitops/app-service.yaml`, `ENTREGA2/argocd/argocd-server-lb-patch.yaml`, `ENTREGA3/istio-gateway-values.yaml` |
| 4. Sin reglas `0.0.0.0/0` | Se restringen `default-allow-*` de la red default; la regla de Istio solo admite el rango del plano de control | `00-cluster/endurecer-firewall.sh`, `ENTREGA3/firewall-istio.sh` |

Comprobación: `bash 00-cluster/verificar-seguridad.sh` (su salida está en `evidencias/` de cada entrega).

## Orden de ejecución

1. `00-cluster`: `crear-cluster.sh` → `endurecer-firewall.sh`
2. `ENTREGA1/README.md` (al final, `kubectl delete -f ENTREGA1/`)
3. `ENTREGA2/README.md` (tag `p08-entrega2` antes de empezar la 3)
4. `ENTREGA3/README.md`
5. `bash 00-cluster/limpiar.sh --con-registry`
