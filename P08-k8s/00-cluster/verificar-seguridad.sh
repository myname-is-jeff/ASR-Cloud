#!/usr/bin/env bash
# =============================================================================
#  verificar-seguridad.sh — Evidencia de los 4 requisitos de seguridad comunes.
#  Lanzalo al final de cada entrega y guardá la salida en evidencias/:
#     bash 00-cluster/verificar-seguridad.sh | tee ENTREGA1/evidencias/seguridad.txt
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")"
source ./config.env

t() { echo -e "\n\e[1;33m### $*\e[0m"; }

t "Requisito 1a · Nodos sin IP pública (EXTERNAL_IP vacía)"
gcloud compute instances list --filter="name~^gke-${CLUSTER_NAME}" \
  --format="table(name,zone.basename(),networkInterfaces[0].networkIP:label=INTERNAL_IP,networkInterfaces[0].accessConfigs[0].natIP:label=EXTERNAL_IP)"
gcloud container clusters describe "$CLUSTER_NAME" --zone "$ZONE" \
  --format="yaml(privateClusterConfig.enablePrivateNodes,privateClusterConfig.masterIpv4CidrBlock)"

t "Requisito 1b · Cloud NAT"
gcloud compute routers nats describe "$NAT_NAME" --router "$NAT_ROUTER" --region "$REGION" \
  --format="yaml(name,natIpAllocateOption,sourceSubnetworkIpRangesToNat,logConfig.enable)"
echo "IP de salida del NAT:"
gcloud compute routers get-status "$NAT_ROUTER" --region "$REGION" \
  --format="value(result.natStatus[0].autoAllocatedNatIps)"
echo "IP con la que sale un pod a internet (debe coincidir con la del NAT):"
kubectl delete pod nat-test --ignore-not-found >/dev/null 2>&1
kubectl run nat-test --restart=Never --image=curlimages/curl:8.11.1 -- \
  curl -s --max-time 15 https://ifconfig.me >/dev/null
kubectl wait --for=jsonpath='{.status.phase}'=Succeeded pod/nat-test --timeout=120s >/dev/null 2>&1
kubectl logs nat-test; echo
kubectl delete pod nat-test --wait=false >/dev/null 2>&1

t "Requisito 2 · API server restringido a MI_IP ($MI_IP)"
gcloud container clusters describe "$CLUSTER_NAME" --zone "$ZONE" \
  --format="yaml(masterAuthorizedNetworksConfig)"

t "Requisito 3 · Services LoadBalancer y sus IPs permitidas"
kubectl get svc -A -o json | python3 -c '
import json, sys
rows = [("NAMESPACE", "NAME", "EXTERNAL-IP", "LOADBALANCERSOURCERANGES")]
for s in json.load(sys.stdin)["items"]:
    if s["spec"].get("type") != "LoadBalancer":
        continue
    ing = s.get("status", {}).get("loadBalancer", {}).get("ingress", [{}])
    rows.append((s["metadata"]["namespace"], s["metadata"]["name"],
                 ing[0].get("ip", "<pending>"),
                 ",".join(s["spec"].get("loadBalancerSourceRanges", [])) or "!! SIN RESTRINGIR !!"))
w = [max(len(r[i]) for r in rows) for i in range(4)]
for r in rows:
    print("  ".join(c.ljust(w[i]) for i, c in enumerate(r)))
'

t "Requisito 4 · Reglas de firewall que PERMITEN tráfico desde 0.0.0.0/0 (debe salir vacío)"
# Solo cuentan las reglas ALLOW: las DENY con 0.0.0.0/0 (p. ej. las k8s2-...-deny que GKE
# crea para cada LoadBalancer) bloquean internet, no lo abren.
ABIERTAS=$(gcloud compute firewall-rules list \
  --format="csv[no-heading,separator='|'](name,network.basename(),direction,sourceRanges.list(separator=' '),allowed[].IPProtocol.list(separator=' '))" |
  awk -F'|' '$3=="INGRESS" && $5!="" && (" " $4 " ") ~ / 0\.0\.0\.0\/0 / {print "  " $1 "  (" $2 ")  " $4}')
echo "${ABIERTAS:-  (ninguna regla ALLOW con 0.0.0.0/0)}"
echo
echo "Todas las reglas de firewall del proyecto (ALLOW = permite, DENY = bloquea):"
gcloud compute firewall-rules list \
  --format="table(name,network.basename():label=NETWORK,direction,priority,sourceRanges.list():label=SRC_RANGES,allowed[].map().firewall_rule().list():label=ALLOW,denied[].map().firewall_rule().list():label=DENY)"
echo "(fin)"
