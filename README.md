<img src="assets/logo-icai.png" align="center"
     width="216" height="82">
<img src="https://upload.wikimedia.org/wikipedia/commons/3/39/Kubernetes_logo_without_workmark.svg" align="right"
     width="82" height="82">
# ASR-Cloud

Repositorio de las prácticas de la materia **Arquitectura y Servicios de Red (ASR)** en ICAI – Universidad Pontificia Comillas, curso 2026-27.

**Docente:** Agustín Fernando Gómez Lamela ([enunciados](https://github.com/AgustinICAI/asr-cloud-26))

**Alumnos:** Juan Bautista Olivera · Iñigo Martínez de la Riva

## Table Of Content
 - [Contenido](#contenido)
 - [Entorno de trabajo](#entorno-de-trabajo)
 - [Mapa de Directorios](#mapa-de-archivos-y-directorios)
 - [Seguridad](#seguridad)
 - [License](#license)

## Contenido

Aca se suben las soluciones de las prácticas de entrega de la parte cloud de la materia (Google Cloud), con los manifiestos, scripts y evidencias de cada una. Los enunciados y el código de partida son del repositorio del docente.

| Práctica | Tema | Estado |
|---|---|---|
| `P08-k8s` | Ecosistema de Kubernetes en GKE: autoescalado con k6, GitOps con ArgoCD y canary con Istio | 🚧 En curso |

## Entorno de trabajo

Todo se lanza desde una VM Ubuntu Server preparada con `setup-asr-vm.sh` (gcloud, kubectl, Docker, Terraform, helm, k9s, argocd, istioctl, k6...).

```bash
git clone https://github.com/myname-is-jeff/ASR-Cloud.git ~/ASR-Cloud
git clone https://github.com/AgustinICAI/asr-cloud-26.git ~/asr-cloud-26   # enunciados (solo lectura)
cd ~/ASR-Cloud/P08-k8s && source 00-cluster/config.env
```

## Mapa de Archivos y Directorios

1. P08-k8s -> Extendiendo Kubernetes con herramientas del ecosistema
    1. 00-cluster -> Clúster GKE privado (Cloud NAT, API server restringido, CA + NAP), verificación de seguridad y limpieza
    2. ENTREGA1 -> HPA + Cluster Autoscaler/NAP validados con una prueba de carga k6 (Job + ConfigMap)
    3. ENTREGA2 -> GitOps con ArgoCD: autosync, self-heal y webhook de GitHub
    4. gitops -> Manifiestos de la app Flask + Redis que despliega ArgoCD (fuente de verdad)
    5. ENTREGA3 -> Canary release 90/10 con Istio (Gateway + DestinationRule + VirtualService)

## Seguridad

Todos los clústeres cumplen los requisitos comunes de la práctica: nodos sin IP pública (salida por Cloud NAT), API server accesible solo desde nuestra IP, Services `LoadBalancer` con `loadBalancerSourceRanges` y ninguna regla de firewall abierta a `0.0.0.0/0`. En el repo **no** hay secretos: el secreto del webhook de ArgoCD, las claves y los kubeconfig quedan fuera (ver `.gitignore`).

## License
GNU GENERAL PUBLIC LICENSE
