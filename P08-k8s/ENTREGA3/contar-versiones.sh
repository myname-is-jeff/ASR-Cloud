#!/usr/bin/env bash
# Lanza N peticiones (100 por defecto) y cuenta qué versión ha respondido cada una
# por la cabecera X-App-Version (la v1 no la envía).
#   bash ENTREGA3/contar-versiones.sh <IP> [N]
#   IP = EXTERNAL-IP del istio-ingressgateway (canary) o del Service asr-flask (comparación)
set -uo pipefail
IP="${1:?uso: $0 <IP> [N]}"; N="${2:-100}"
for i in $(seq "$N"); do
  v=$(curl -s -D - -o /dev/null --max-time 5 "http://$IP/" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-app-version"{print $2}')
  echo "${v:-v1}"
done | sort | uniq -c | awk -v n="$N" '{printf "%-3s %3d / %d  (%.0f %%)\n", $2, $1, n, 100*$1/n}'
