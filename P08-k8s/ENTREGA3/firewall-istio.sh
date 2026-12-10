#!/usr/bin/env bash
# =============================================================================
#  firewall-istio.sh — Con nodos privados, el plano de control de GKE solo llega
#  a los nodos por los puertos que GKE abre (443, 10250). Los webhooks de istiod
#  (inyección de sidecars y validación de recursos) escuchan en el 15017: sin esta
#  regla, el API server puede dar timeout al llamarlos.
#  Origen: SOLO el rango del plano de control (masterIpv4CidrBlock), nunca 0.0.0.0/0.
#  Destino: solo los nodos del clúster (su network tag gke-<cluster>-<hash>-node).
#
#  Nota: en clústeres GKE recientes (Private Service Connect) GKE no crea la regla
#  gke-<cluster>-<hash>-master; por eso el tag de destino se lee de los propios nodos.
#  Uso (desde P08-k8s):  bash ENTREGA3/firewall-istio.sh   (antes de instalar istiod)
# =============================================================================
set -Eeuo pipefail
cd "$(dirname "$0")"
source ../00-cluster/config.env
RULE="allow-master-to-istiod-${CLUSTER_NAME}"

# Rango del plano de control
SRC=$(gcloud container clusters describe "$CLUSTER_NAME" --zone "$ZONE" \
  --format="value(privateClusterConfig.masterIpv4CidrBlock)")
SRC="${SRC:-$MASTER_CIDR}"

# Network tag de los nodos (el que termina en -node)
TARGET_TAG=$(gcloud compute instances list \
  --format="value(name,tags.items.list(separator=' '))" |
  awk -v c="gke-${CLUSTER_NAME}-" '$1 ~ "^"c { for (i=2;i<=NF;i++) if ($i ~ "^"c ".*-node$") { print $i; exit } }')
if [[ -z "$TARGET_TAG" ]]; then
  echo "No encuentro el network tag de los nodos de $CLUSTER_NAME" >&2; exit 1
fi

echo "==> Plano de control: $SRC   ·   Tag de los nodos: $TARGET_TAG"
if gcloud compute firewall-rules describe "$RULE" >/dev/null 2>&1; then
  echo "==> La regla $RULE ya existe"
else
  echo "==> Creando $RULE: tcp:15017 desde $SRC hacia $TARGET_TAG"
  gcloud compute firewall-rules create "$RULE" \
    --network "$NETWORK" --direction INGRESS --action ALLOW \
    --rules tcp:15017 --source-ranges "$SRC" --target-tags "$TARGET_TAG"
fi

gcloud compute firewall-rules describe "$RULE" \
  --format="table(name,direction,sourceRanges.list():label=SRC_RANGES,allowed[].map().firewall_rule().list():label=ALLOW,targetTags.list():label=TARGET_TAGS)"
