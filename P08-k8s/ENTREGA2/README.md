# 🚀 ENTREGA 2 · GitOps con ArgoCD (autosync + self-heal + webhook)

- **Repositorio Git (fuente de verdad):** <https://github.com/myname-is-jeff/ASR-Cloud>
- **Manifiestos de la P07 que despliega ArgoCD:** [`P08-k8s/gitops/`](../gitops)
- **Manifiesto de la `Application`:** [`argocd/application.yaml`](argocd/application.yaml)
  (`syncPolicy.automated` con `prune: true` y `selfHeal: true`)
- **LoadBalancer de ArgoCD restringido:** [`argocd/argocd-server-lb-patch.yaml`](argocd/argocd-server-lb-patch.yaml)

## ▶️ Pasos (desde la carpeta `P08-k8s`, en la VM)

```bash
source 00-cluster/config.env
kubectl delete -f ENTREGA1/ --ignore-not-found   # a partir de aquí la app la despliega ArgoCD

# 0) Los nodos no tienen IP pública: comprobamos que llegan a GitHub por Cloud NAT
kubectl run nat-github --rm -i --restart=Never --quiet --image=curlimages/curl:8.11.1 -- \
  curl -sI https://github.com | head -1          # HTTP/2 200

# 1) Instalar ArgoCD (guía oficial)
kubectl create namespace argocd
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait -n argocd --for=condition=Ready pods --all --timeout=5m
kubectl get pods -n argocd                       # todos Running  → captura

# 2) Exponer argocd-server con un LoadBalancer restringido (nuestra IP + webhooks de GitHub)
kubectl patch svc argocd-server -n argocd --patch-file ENTREGA2/argocd/argocd-server-lb-patch.yaml
kubectl get svc argocd-server -n argocd -w       # esperar EXTERNAL-IP, Ctrl+C
export ARGOCD_IP=$(kubectl get svc argocd-server -n argocd -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
argocd admin initial-password -n argocd          # contraseña inicial de admin
#   UI: https://$ARGOCD_IP  (certificado autofirmado → "Avanzado / Continuar")
argocd login $ARGOCD_IP --username admin --insecure

# 3) Desplegar la P07 desde Git
kubectl apply -f ENTREGA2/argocd/application.yaml
argocd app wait asr-flask-redis --health --sync --timeout 300
argocd app get asr-flask-redis                   # Synced / Healthy  → captura (también en la UI)
export APP_IP=$(kubectl get svc asr-flask -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
curl -X POST http://$APP_IP/ -H "Content-Type: application/json" -d '{"name": "Alice"}'; curl http://$APP_IP/
```

### 4️⃣ Comprobar el `selfHeal`

```bash
# Terminal A: observar las réplicas
kubectl get deploy asr-flask -w
# Terminal B: cambio "a mano" que no está en Git
date; kubectl scale deploy asr-flask --replicas=5
#  → en la terminal A se ve 5 y, a los pocos segundos, vuelve a 2 solo
argocd app history asr-flask-redis
kubectl get events --field-selector involvedObject.name=asr-flask --sort-by=.lastTimestamp | tail
kubectl -n argocd logs statefulset/argocd-application-controller --since=5m \
  | grep -Ei 'selfheal|self-heal|Initiated automated sync|Partial sync' | tee ENTREGA2/evidencias/selfheal.log
```

### 5️⃣ Webhook de GitHub

```bash
# Secreto compartido (NO se sube a Git ni sale en las capturas)
export WEBHOOK_SECRET=$(openssl rand -hex 20); echo "$WEBHOOK_SECRET"   # copialo para GitHub
kubectl -n argocd patch secret argocd-secret --type merge \
  -p "{\"stringData\":{\"webhook.github.secret\":\"$WEBHOOK_SECRET\"}}"
echo "Payload URL: https://$ARGOCD_IP/api/webhook"
```

En GitHub → repo `ASR-Cloud` → **Settings → Webhooks → Add webhook**:

| Campo | Valor |
|---|---|
| Payload URL | `https://<ARGOCD_IP>/api/webhook` |
| Content type | `application/json` |
| Secret | el `WEBHOOK_SECRET` anterior |
| SSL verification | **Disable** (ArgoCD usa un certificado autofirmado; el secreto sigue firmando cada envío con HMAC) |
| Events | *Just the push event* |

Prueba: subir réplicas en Git y ver que ArgoCD sincroniza al instante (sin esperar los 3 min de *polling*):

```bash
# en tu clon del repo
sed -i 's/replicas: 2/replicas: 3/' P08-k8s/gitops/app-deployment.yaml
git commit -am "P08 E2: asr-flask a 3 réplicas (prueba webhook)" && date && git push
kubectl get deploy asr-flask -w                  # pasa a 3 en segundos
kubectl -n argocd logs deploy/argocd-server --since=5m | grep -i webhook \
  | tee ENTREGA2/evidencias/webhook.log          # "Received push event repo: ..."
argocd app get asr-flask-redis                   # revisión = hash del commit recién subido
```

En GitHub, **Settings → Webhooks → Recent Deliveries** muestra la entrega con respuesta `200` (captura sin el secreto).

### 6️⃣ Evidencia de seguridad

```bash
bash 00-cluster/verificar-seguridad.sh | tee ENTREGA2/evidencias/seguridad.txt
kubectl get svc argocd-server -n argocd -o jsonpath='{.spec.loadBalancerSourceRanges}'; echo
```

> Si tu IP pública cambia, hay que actualizarla en `00-cluster/config.env`, en los
> `loadBalancerSourceRanges` (Git + parche de ArgoCD) y en el clúster:
> `gcloud container clusters update $CLUSTER_NAME --zone $ZONE --enable-master-authorized-networks --master-authorized-networks $MI_IP`.
