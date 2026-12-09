#!/usr/bin/env bash
# =============================================================================
#  firewall-istio.sh — Con nodos privados, GKE solo deja que el plano de control
#  llegue a los nodos por 443 y 10250. Los webhooks de istiod (inyección de
#  sidecars y validación de recursos) escuchan en el 15017, así que sin esta
#  regla el API server da timeout al llamarlos.
#  Origen: SOLO el rango del plano de control (MASTER_CIDR), no 0.0.0.0/0.
#  Uso (desde P08-k8s):  bash ENTREGA3/firewall-istio.sh   (antes de instalar istiod)
# =============================================================================
set -Eeuo pipefail
cd "$(dirname "$0")"
source ../00-cluster/config.env

echo "==> Regla que GKE creó para el plano de control:"
gcloud compute firewall-rules list --filter="name~^gke-${CLUSTER_NAME}-[0-9a-z]*-master" \
  --format="table(name,sourceRanges.list():label=SRC_RANGES,allowed[].map().firewall_rule().list():label=ALLOW,targetTags.list():label=TARGET_TAGS)"

TARGET_TAG=$(gcloud compute firewall-rules list --filter="name~^gke-${CLUSTER_NAME}-[0-9a-z]*-master" \
  --format="value(targetTags.list())" | head -1)
SRC=$(gcloud container clusters describe "$CLUSTER_NAME" --zone "$ZONE" \
  --format="value(privateClusterConfig.masterIpv4CidrBlock)")
SRC="${SRC:-$MASTER_CIDR}"

echo "==> Creando allow-master-to-istiod-${CLUSTER_NAME}: tcp:15017 desde $SRC hacia $TARGET_TAG"
gcloud compute firewall-rules create "allow-master-to-istiod-${CLUSTER_NAME}" \
  --network "$NETWORK" --direction INGRESS --action ALLOW \
  --rules tcp:15017 --source-ranges "$SRC" --target-tags "$TARGET_TAG"
