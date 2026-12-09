#!/usr/bin/env bash
# =============================================================================
#  endurecer-firewall.sh — Requisito de seguridad 4: ninguna regla de firewall
#  abierta a todo internet (0.0.0.0/0) hacia los nodos.
#
#  La red "default" de GCP trae de serie default-allow-ssh, default-allow-rdp y
#  default-allow-icmp abiertas a 0.0.0.0/0, y se aplican a TODAS las VMs de la
#  red (también a los nodos de GKE). En vez de borrarlas, las restringimos a
#  MI_IP + el rango de IAP (35.235.240.0/20, por si se usa "gcloud compute ssh
#  --tunnel-through-iap").
#
#  Uso (desde la carpeta P08-k8s):   bash 00-cluster/endurecer-firewall.sh
# =============================================================================
set -Eeuo pipefail
cd "$(dirname "$0")"
source ./config.env

IAP_RANGE="35.235.240.0/20"

# Reglas INGRESS de la red $NETWORK con 0.0.0.0/0 entre sus orígenes.
# (El filtrado se hace aquí y no con --filter: gcloud no traduce bien las regex a la API.)
reglas_abiertas() {
  gcloud compute firewall-rules list \
    --format="csv[no-heading,separator='|'](name,network.basename(),direction,sourceRanges.list(separator=' '),allowed[].IPProtocol.list(separator=' '))" |
  awk -F'|' -v net="$NETWORK" '$2==net && $3=="INGRESS" && $5!="" && (" " $4 " ") ~ / 0\.0\.0\.0\/0 / {print $1}'
}

echo -e "\e[1;34m==> Reglas INGRESS abiertas a 0.0.0.0/0 en la red $NETWORK (antes):\e[0m"
ABIERTAS=$(reglas_abiertas)
echo "${ABIERTAS:-  (ninguna)}"

for rule in $ABIERTAS; do
  echo "  - Restringiendo $rule a $MI_IP,$IAP_RANGE"
  gcloud compute firewall-rules update "$rule" --source-ranges="$MI_IP,$IAP_RANGE" --quiet
done

echo -e "\n\e[1;34m==> Reglas INGRESS abiertas a 0.0.0.0/0 (después, debe salir vacío):\e[0m"
echo "$(reglas_abiertas)" | sed 's/^$/  (ninguna)/'

echo -e "\n\e[1;34m==> Estado de las reglas de la red $NETWORK:\e[0m"
gcloud compute firewall-rules list \
  --format="table(name,network.basename():label=NETWORK,direction,sourceRanges.list():label=SRC_RANGES,allowed[].map().firewall_rule().list():label=ALLOW)"
