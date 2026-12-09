#!/usr/bin/env bash
# =============================================================================
#  endurecer-firewall.sh — Requisito de seguridad 4: ninguna regla de firewall
#  abierta a todo internet (0.0.0.0/0) hacia los nodos.
#
#  La red "default" de GCP trae de serie default-allow-ssh, default-allow-rdp y
#  default-allow-icmp abiertas a 0.0.0.0/0, y se aplican a TODAS las VMs de la
#  red (también a los nodos de GKE). En vez de borrarlas, las restringimos a
#  MI_IP + el rango de IAP (35.235.240.0/20, por si usás "gcloud compute ssh
#  --tunnel-through-iap" en otras prácticas).
#
#  Uso (desde la carpeta P08-k8s):   bash 00-cluster/endurecer-firewall.sh
# =============================================================================
set -Eeuo pipefail
cd "$(dirname "$0")"
source ./config.env

IAP_RANGE="35.235.240.0/20"

echo -e "\e[1;34m==> Reglas INGRESS abiertas a 0.0.0.0/0 en la red $NETWORK (antes):\e[0m"
gcloud compute firewall-rules list \
  --filter="network~/${NETWORK}\$ AND direction=INGRESS AND sourceRanges:0.0.0.0/0" \
  --format="table(name,sourceRanges.list(),allowed[].map().firewall_rule().list())"

for rule in $(gcloud compute firewall-rules list \
    --filter="network~/${NETWORK}\$ AND direction=INGRESS AND sourceRanges:0.0.0.0/0" \
    --format="value(name)"); do
  echo "  - Restringiendo $rule a $MI_IP,$IAP_RANGE"
  gcloud compute firewall-rules update "$rule" --source-ranges="$MI_IP,$IAP_RANGE" --quiet
done

echo -e "\n\e[1;34m==> Reglas INGRESS abiertas a 0.0.0.0/0 (después, debe salir vacío):\e[0m"
gcloud compute firewall-rules list \
  --filter="network~/${NETWORK}\$ AND direction=INGRESS AND sourceRanges:0.0.0.0/0" \
  --format="table(name,sourceRanges.list())"
