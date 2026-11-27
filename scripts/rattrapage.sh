#!/usr/bin/env bash
# Rattrapage : pose la solution d'une partie du TP pour pouvoir continuer. À signaler dans REPONSES.md.
set -euo pipefail
cd "$(dirname "$0")/.."
N="${1:-}"
case "$N" in
  1|2|3|4) ;;
  *) echo "Usage : scripts/rattrapage.sh <1|2|3|4>   (numéro de la partie à rattraper)" >&2; exit 2 ;;
esac
cp -R "scripts/rattrapage/partie-$N/." .
if [[ $N == 2 ]]; then
  K=k8s/kustomization.yaml
  sed -i.bak 's/\r$//' "$K" && rm -f "$K.bak"   # fins de ligne Windows éventuelles
  if ! grep -Eq '^[[:space:]]*-[[:space:]]*(\./)?front\.yaml[[:space:]]*$' "$K"; then
    sed -i.bak 's/^\([[:space:]]*\)- strapi\.yaml[[:space:]]*$/&\n\1- front.yaml/' "$K" && rm -f "$K.bak"
  fi
  grep -Eq '^[[:space:]]*-[[:space:]]*(\./)?front\.yaml[[:space:]]*$' "$K" \
    || { echo "Impossible d'ajouter front.yaml à $K : ajoutez « - front.yaml » sous « - strapi.yaml » à la main." >&2; exit 1; }
fi
if [[ $N == 3 ]]; then
  origin=$(git remote get-url origin)
  # Seuls le compte et le nom du dépôt sont repris : jamais d'identifiant ni de jeton contenu dans l'URL
  if [[ $origin =~ github\.com[:/]([^/]+)/([^/]+)/?$ ]]; then
    owner=${BASH_REMATCH[1]}; repo=${BASH_REMATCH[2]%.git}
  else
    echo "origin ($origin) n'est pas un dépôt GitHub : écrivez repoURL à la main dans argocd/application.yaml." >&2; exit 1
  fi
  if [[ ${owner,,}/${repo,,} == wissemwis/devops2-tp5 ]]; then
    echo "origin pointe vers le dépôt de l'enseignant, pas vers votre fork : clonez votre fork (partie 0)." >&2; exit 1
  fi
  sed -i.bak "s|__URL_DU_FORK__|https://github.com/$owner/$repo.git|" argocd/application.yaml && rm -f argocd/application.yaml.bak
fi
echo "Solution de la partie $N posée :"
git status --short
echo "⚠ Signalez ce rattrapage dans REPONSES.md, puis relisez les fichiers posés : vous devez savoir les expliquer."
