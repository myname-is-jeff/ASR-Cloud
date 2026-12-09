#!/usr/bin/env bash
# =============================================================================
#  crear-cluster.sh — Clúster GKE de la práctica 08 cumpliendo los requisitos
#  de seguridad comunes a las 3 entregas:
#    1. Nodos con IP privada + salida a internet por Cloud NAT
#    2. API server accesible solo desde MI_IP (master-authorized-networks)
#    3. (Services LoadBalancer restringidos: se hace en cada manifiesto)
#    4. Ninguna regla de firewall abierta a 0.0.0.0/0 (ver endurecer-firewall.sh)
#  Además: Cluster Autoscaler + Node Auto Provisioning + release channel rapid.
#
#  Uso (desde la carpeta P08-k8s):   bash 00-cluster/crear-cluster.sh
# =============================================================================
set -Eeuo pipefail
cd "$(dirname "$0")"
source ./config.env

if [[ "$PROJECT_ID" == __* || "$MI_IP" == __* ]]; then
  echo "Rellená PROJECT_ID y MI_IP en 00-cluster/config.env antes de seguir." >&2
  exit 1
fi

paso() { echo -e "\n\e[1;34m==> $*\e[0m"; }

paso "Proyecto por defecto y APIs (activarlas tarda un par de minutos la primera vez)"
gcloud config set project "$PROJECT_ID"
gcloud services enable compute.googleapis.com container.googleapis.com artifactregistry.googleapis.com

paso "Región y zona por defecto"
gcloud config set compute/region "$REGION"
gcloud config set compute/zone "$ZONE"

# -----------------------------------------------------------------------------
# 1) Cloud NAT: única salida a internet de los nodos privados
#    (imágenes de Docker Hub, GitHub para ArgoCD, charts de Helm...)
# -----------------------------------------------------------------------------
paso "Cloud Router + Cloud NAT ($NAT_ROUTER / $NAT_NAME)"
gcloud compute routers describe "$NAT_ROUTER" --region "$REGION" >/dev/null 2>&1 || \
  gcloud compute routers create "$NAT_ROUTER" --network "$NETWORK" --region "$REGION"
gcloud compute routers nats describe "$NAT_NAME" --router "$NAT_ROUTER" --region "$REGION" >/dev/null 2>&1 || \
  gcloud compute routers nats create "$NAT_NAME" \
    --router "$NAT_ROUTER" --region "$REGION" \
    --auto-allocate-nat-external-ips \
    --nat-all-subnet-ip-ranges \
    --enable-logging

# -----------------------------------------------------------------------------
# 2) Clúster GKE
# -----------------------------------------------------------------------------
paso "Creando el clúster $CLUSTER_NAME (tarda ~10 min)"
gcloud container clusters create "$CLUSTER_NAME" \
  --zone "$ZONE" \
  --release-channel rapid \
  --network "$NETWORK" \
  --enable-ip-alias \
  --enable-private-nodes \
  --master-ipv4-cidr "$MASTER_CIDR" \
  --enable-master-authorized-networks \
  --master-authorized-networks "$MI_IP" \
  --machine-type e2-medium \
  --disk-size 30 \
  --num-nodes 1 \
  --enable-autoscaling --min-nodes 1 --max-nodes 3 \
  --enable-autoprovisioning \
  --min-cpu 1 --max-cpu 8 --min-memory 1 --max-memory 32 \
  --autoprovisioning-scopes "https://www.googleapis.com/auth/devstorage.read_only,https://www.googleapis.com/auth/logging.write,https://www.googleapis.com/auth/monitoring" \
  --autoscaling-profile optimize-utilization \
  --labels asignatura=asr,practica=p08

paso "Credenciales para kubectl"
gcloud container clusters get-credentials "$CLUSTER_NAME" --zone "$ZONE"
kubectl get nodes -o wide

# -----------------------------------------------------------------------------
# 3) Artifact Registry + imagen v1 de la app (código de la práctica 07)
# -----------------------------------------------------------------------------
paso "Artifact Registry ($AR_REPO)"
gcloud artifacts repositories describe "$AR_REPO" --location "$REGION" >/dev/null 2>&1 || \
  gcloud artifacts repositories create "$AR_REPO" \
    --repository-format=docker --location="$REGION" \
    --description="Repo docker practicas ASR"
gcloud auth configure-docker "${REGION}-docker.pkg.dev" --quiet

PROJECT_NUMBER=$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${PROJECT_NUMBER}-compute@developer.gserviceaccount.com" \
  --role="roles/artifactregistry.reader" --condition=None >/dev/null

paso "Construyendo y subiendo $APP_IMAGE_V1"
docker build --platform linux/amd64 -t "$APP_IMAGE_V1" "$AGUSTIN_REPO/07-k8s-init/app"
docker push "$APP_IMAGE_V1"

paso "Listo. Siguiente: bash 00-cluster/endurecer-firewall.sh"
