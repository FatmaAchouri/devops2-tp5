#!/usr/bin/env bash
# Installe Argo CD dans minikube (version épinglée) et affiche le mot de passe admin. Relançable sans risque.
set -euo pipefail
ARGOCD_VERSION=v3.6.3
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f - >/dev/null
echo "Installation d'Argo CD $ARGOCD_VERSION…"
kubectl apply -n argocd --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/$ARGOCD_VERSION/manifests/install.yaml" >/dev/null
# Aucun webhook GitHub ne peut joindre votre poste : Argo CD relit Git toutes les 30 s (3 min par défaut)
kubectl -n argocd patch configmap argocd-cm --type merge -p '{"data":{"timeout.reconciliation":"30s"}}' >/dev/null
kubectl -n argocd rollout restart statefulset/argocd-application-controller >/dev/null
echo "Attente des pods Argo CD (2 à 5 minutes au premier lancement)…"
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=600s
for d in argocd-server argocd-repo-server argocd-redis; do
  kubectl -n argocd rollout status "deploy/$d" --timeout=600s
done
until kubectl -n argocd get secret argocd-initial-admin-secret >/dev/null 2>&1; do sleep 3; done
pw=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)
echo
echo "Argo CD est prêt. Dans un autre terminal :"
echo "  kubectl -n argocd port-forward svc/argocd-server 8080:443"
echo "puis https://localhost:8080 (acceptez le certificat), utilisateur admin, mot de passe : $pw"
