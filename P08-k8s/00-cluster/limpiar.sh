#!/usr/bin/env bash
# =============================================================================
#  limpiar.sh — Borra todo lo de la práctica 08 para no gastar crédito.
#  Orden: Services LoadBalancer (para liberar los balanceadores) → clúster →
#  regla de Istio → Cloud NAT/Router → (opcional) Artifact Registry.
#
#  Uso (desde la carpeta P08-k8s):   bash 00-cluster/limpiar.sh [--con-registry]
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")"
source ./config.env

echo "==> Borrando Services LoadBalancer (libera los balanceadores de GCP)"
kubectl get svc -A -o jsonpath='{range .items[?(@.spec.type=="LoadBalancer")]}{.metadata.namespace} {.metadata.name}{"\n"}{end}' |
  while read -r ns name; do [[ -n "$ns" ]] && kubectl delete svc "$name" -n "$ns" --wait=true; done

echo "==> Borrando el clúster $CLUSTER_NAME"
gcloud container clusters delete "$CLUSTER_NAME" --zone "$ZONE" --quiet

echo "==> Borrando la regla de firewall de Istio (si existe)"
gcloud compute firewall-rules delete "allow-master-to-istiod-${CLUSTER_NAME}" --quiet 2>/dev/null || true

echo "==> Borrando Cloud NAT y Cloud Router"
gcloud compute routers nats delete "$NAT_NAME" --router "$NAT_ROUTER" --region "$REGION" --quiet
gcloud compute routers delete "$NAT_ROUTER" --region "$REGION" --quiet

if [[ "${1:-}" == "--con-registry" ]]; then
  echo "==> Borrando el repositorio de Artifact Registry $AR_REPO"
  gcloud artifacts repositories delete "$AR_REPO" --location "$REGION" --quiet
fi

echo "==> Lo que queda (debería estar vacío):"
gcloud container clusters list
gcloud compute forwarding-rules list
gcloud compute instances list --filter="name~^gke-${CLUSTER_NAME}"
