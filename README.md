# TP5 — CI/CD, GitOps et Kubernetes

**Module :** DevOps 2 (ECUE733) · **Travail :** individuel, en classe (à terminer chez vous si besoin)

En séance 6, la chaîne de livraison du site des cours tenait dans Jenkins : un job lançait le lint
et les tests, un autre jouait un playbook **Ansible** qui installait Docker sur une VM de préprod et
y lançait un `compose.yml`. Quelqu'un (Jenkins) **poussait** la nouvelle version sur le serveur.

Dans ce TP, vous refaites la même chaîne avec les outils d'aujourd'hui :

- **GitHub Actions** remplace Jenkins : l'intégration continue tourne sur les machines de GitHub ;
- **Kubernetes** (votre minikube) remplace la VM et Docker Compose : le site devient des *pods* ;
- **Argo CD** remplace Ansible : installé dans le cluster, il **tire** l'état voulu depuis votre
  dépôt Git et l'applique. Plus personne ne lance de commande sur le cluster.

```
 Votre poste                                   GitHub (votre fork)
 ┌──────────────── minikube ────────────────┐   ┌──────────────────────────────────┐
 │ ns argocd : Argo CD ── lit k8s/ (30 s) ──┼──►│ main : code + k8s/ + workflows   │
 │      │ applique                          │   │   push/PR ─► ci.yml : lint, tests│
 │      ▼                                   │   │   tag v* ─► release.yml :        │
 │ ns cours :                               │   │     ci → image (GHCR) → livrer   │
 │   front  (Deployment + Service)          │   │     (commit de la version        │
 │   strapi (Deployment + Service)          │   │      dans k8s/)                  │
 │   postgres (StatefulSet + PVC + Service) │◄── images ── ghcr.io                 │
 └──────────────────────────────────────────┘   └──────────────────────────────────┘
```

> **La règle à retenir : la CI construit et publie, Git décrit, Argo CD applique.**
>
> | Séance 6 (démo)                    | TP5                                        |
> |------------------------------------|--------------------------------------------|
> | Jenkins (jobs freestyle)           | GitHub Actions (`ci.yml`, `release.yml`)   |
> | Ansible + `compose.yml` sur une VM | Manifests Kubernetes appliqués par Argo CD |
> | Conteneurs `front`, `strapi`, `postgres` | Pods, Services, Secret, volume persistant |
> | Nexus (registre d'images)          | GHCR, le registre de GitHub (`ghcr.io`)    |

## Objectifs

À la fin du TP, vous saurez :

1. écrire un **workflow GitHub Actions** d'intégration continue et lire un run rouge ;
2. déployer une application multi-services sur **Kubernetes** (Deployment, StatefulSet, Service,
   Secret, volume persistant) et la faire tenir face aux pannes ;
3. confier le déploiement à **Argo CD** : le cluster suit Git, et seulement Git ;
4. **livrer une version** par un simple tag Git, de bout en bout ;
5. **revenir en arrière** par Git.

## Prérequis

- Un **compte GitHub**, connecté dans votre navigateur.
- `git` : `git --version`.
- **minikube** et **kubectl** : `minikube version` et `kubectl version --client`.
- **Environ 4 Go de RAM disponibles pour minikube** et 10 Go de disque. Arrêtez les stacks des TP
  précédents (`docker compose down` dans leurs dossiers) et fermez les applications gourmandes.
- Sous Windows, lancez toutes les commandes et les scripts `scripts/*.sh` depuis **Git Bash**.
- Node.js et Docker ne sont **pas** nécessaires sur votre poste pour ce TP : les builds tournent sur
  GitHub, les conteneurs dans minikube.

## Structure du dépôt

```
.
├── README.md                   # cet énoncé
├── REPONSES.md                 # vos réponses (à compléter)
├── frontend/                   # site Next.js et ses tests (inchangé depuis la séance 6)
├── backend/                    # Strapi (pour information : son image vous est fournie)
├── .github/workflows/          # vos workflows : ci.yml (partie 1), release.yml (partie 4)
├── k8s/                        # l'état voulu de l'application, lu par Argo CD
│   ├── kustomization.yaml      # liste des manifests + versions des images (fourni)
│   ├── namespace.yaml          # fourni
│   ├── secret.yaml             # fourni
│   ├── postgres.yaml           # fourni
│   ├── strapi.yaml             # fourni
│   └── front.yaml              # vous l'écrivez (partie 2)
├── argocd/
│   └── application.yaml        # vous l'écrivez (partie 3)
├── captures/                   # vos captures d'écran
└── scripts/
    ├── install-argocd.sh       # installe Argo CD dans minikube (partie 3)
    └── rattrapage.sh           # en cas de blocage : pose la solution d'une partie
```

> **Rendu progressif.** Répondez aux questions dans `REPONSES.md` au fil de l'eau, et faites les
> **commits demandés** au moment indiqué : ils font partie de l'évaluation. Poussez (`git push`)
> après chaque commit : c'est le push qui déclenche la chaîne.

---

## Partie 0 — Mise en route

1. **Forkez** ce dépôt (bouton *Fork*, en haut à droite), en gardant le nom `devops2-tp5`.
2. Sur votre fork, ouvrez l'onglet **Actions** et cliquez sur **I understand my workflows, go ahead
   and enable them**.

   > **Pourquoi ?** Par sécurité, GitHub désactive les workflows sur un fork : sans ce clic, vos
   > pushes ne déclencheront rien.

3. Clonez votre fork et démarrez minikube :

   ```bash
   git clone <url-de-votre-fork> tp5 && cd tp5
   minikube start --cpus 2 --memory 4g
   ```

> ✅ **Vérifiez :**
> - `kubectl get nodes` affiche `minikube   Ready` ;
> - les ports 3000, 1337 et 8080 de votre poste sont libres : http://localhost:3000 ne doit
>   **rien** afficher. Si un site répond, c'est une stack d'un TP précédent : arrêtez-la
>   (`docker compose down` dans son dossier). Sinon, plus loin, vous verriez **l'ancienne version**
>   de ce site à la place de celle de minikube.

## Partie 1 — Intégration continue

Un workflow GitHub Actions est un fichier YAML rangé dans `.github/workflows/`. GitHub le lit à
chaque push et lance ses **jobs** sur une machine neuve (un *runner*) qu'il fournit.

1. Créez `.github/workflows/ci.yml` avec ce contenu :

<!-- solution: partie-1/.github/workflows/ci.yml -->
```yaml
name: CI
on:
  push:
    branches: [main]
  pull_request:
  workflow_call:

permissions:
  contents: read

jobs:
  tests:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: frontend
    steps:
      - uses: actions/checkout@v7
      - uses: actions/setup-node@v7
        with:
          node-version: 22
          cache: npm
          cache-dependency-path: frontend/package-lock.json
      - run: npm ci
      - run: npm run lint
      - run: npm run test:unit
```

   - `on` : **quand** le workflow tourne — à chaque push sur `main`, à chaque *pull request*, et
     quand un autre workflow l'appelle (`workflow_call`, il servira en partie 4) ;
   - `jobs.tests` : un job, exécuté sur une machine Ubuntu fournie par GitHub (`runs-on`) ;
   - `defaults.run.working-directory` : toutes les commandes `run` se lancent dans `frontend/` ;
   - `uses` : une **action** toute faite. `actions/checkout` récupère votre code,
     `actions/setup-node` installe Node 22 et met en cache les paquets npm (`cache: npm`) ;
   - `run` : une commande shell. Les trois dernières étapes sont exactement celles du job Jenkins
     `site-cours-ci` de la séance 6.

   | Jenkins (séance 6)                   | GitHub Actions                       |
   |--------------------------------------|--------------------------------------|
   | Bloc *Gestion du code source* (Git)  | `uses: actions/checkout@v7`          |
   | *Provide Node & npm* `node-22`       | `uses: actions/setup-node@v7`        |
   | Étape *Exécuter un script shell*     | `run: …`                             |
   | Agent Jenkins                        | `runs-on: ubuntu-latest`             |

2. Commitez et poussez :

   ```bash
   git add .github/workflows/ci.yml
   git commit -m "Ajoute l'intégration continue"
   git push
   ```

   > ✅ **Vérifiez :** onglet **Actions** → le run *CI* passe au **vert** en 1 à 2 minutes. Ouvrez-le :
   > chaque étape a son log. Capture : `captures/ci-vert.png`.

3. **Cassez un test.** Une « amélioration » inverse le tri des cours :

   ```bash
   sed -i 's/a\.session - b\.session/b.session - a.session/' frontend/lib/cours.ts
   git commit -am "Trie les cours de la plus récente à la plus ancienne"
   git push
   ```

   > ✅ **Vérifiez :** le run passe au **rouge**, à l'étape `npm run test:unit`. Le résumé du run
   > affiche une **annotation** sur le test en échec (« trie les cours par numéro de séance »).
   > Capture : `captures/ci-rouge.png`.

4. Annulez le commit fautif :

   ```bash
   git revert --no-edit HEAD
   git push
   ```

   > ✅ **Vérifiez :** le run suivant est **vert**. L'historique de l'onglet *Actions* montre vert →
   > rouge → vert.

> **Bloqué ?** `scripts/rattrapage.sh 1` pose `ci.yml`. Utilisez-le seulement en dernier recours et
> **signalez-le dans `REPONSES.md`**.

➡️ Répondez à **Q1 à Q3**.

## Partie 2 — Kubernetes à la main

Kubernetes ne lance pas des conteneurs « à la main » : on lui **décrit** l'état voulu dans des
manifests YAML, et il fait tout pour l'atteindre et le maintenir. Les manifests de Strapi et de
PostgreSQL vous sont fournis ; vous écrivez celui du front.

| `compose.yml` de la séance 6           | Kubernetes                                                   |
|----------------------------------------|--------------------------------------------------------------|
| un service (`front:`)                  | un **Deployment** (crée et maintient les pods) + un **Service** (nom DNS stable) |
| `environment:` avec mots de passe      | `env:` + un **Secret** lu par `secretKeyRef`                 |
| `volumes: pgdata`                      | un **PersistentVolumeClaim** (volume persistant)             |
| `healthcheck:`                         | `readinessProbe` / `livenessProbe`                           |
| `depends_on: { condition: service_healthy }` | **rien** : un pod qui échoue est redémarré jusqu'à ce que sa dépendance réponde |
| `ports: ["3000:3000"]`                 | un Service interne + `kubectl port-forward`                  |
| `restart: unless-stopped`              | natif : le Deployment maintient le nombre de pods demandé    |

1. Lisez `k8s/kustomization.yaml`, le point d'entrée de `k8s/` :
   - `namespace: cours` : tous les objets vont dans l'espace de noms `cours` ;
   - `resources` : la liste des manifests à appliquer ;
   - `images` : la version de chaque image. Les manifests écrivent seulement `image: cours-front` ;
     **Kustomize** (intégré à `kubectl`) le remplace par
     `ghcr.io/wissemwis/devops2-tp5-front:0.2.0`. Une version = une ligne, ici.

   Lisez aussi `k8s/strapi.yaml` : un **Service** `strapi` puis un **Deployment** `strapi`. Repérez
   `selector` / `labels` (le lien entre les deux), les `env` lus dans le Secret `cours-secrets`, et
   la `readinessProbe` sur `/_health`.

2. Appliquez ce qui existe déjà et regardez les pods démarrer :

   ```bash
   kubectl apply -k k8s/
   kubectl -n cours get pods -w        # Ctrl+C pour quitter
   ```

   Le premier lancement télécharge les images (quelques minutes). PostgreSQL passe `1/1 Running`,
   puis Strapi — qui redémarre peut-être une ou deux fois (colonne `RESTARTS`) avant d'y arriver.

   > ✅ **Vérifiez :** dans un second terminal, `kubectl -n cours port-forward svc/strapi 1337:1337`,
   > puis dans le premier `curl -i http://localhost:1337/_health` → `HTTP/1.1 204 No Content`.
   > Arrêtez le port-forward (Ctrl+C).

3. Créez `k8s/front.yaml` avec ce contenu :

<!-- solution: partie-2/k8s/front.yaml -->
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: front
spec:
  replicas: 2
  selector:
    matchLabels:
      app: front
  template:
    metadata:
      labels:
        app: front
    spec:
      containers:
        - name: front
          image: cours-front
          ports:
            - containerPort: 3000
          env:
            - name: STRAPI_URL
              value: http://strapi:1337
            - name: STRAPI_CLIENT_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: cours-secrets
                  key: strapi-client-password
          readinessProbe:
            httpGet:
              path: /
              port: 3000
            periodSeconds: 5
          resources:
            requests:
              cpu: 100m
              memory: 128Mi
            limits:
              memory: 384Mi
---
apiVersion: v1
kind: Service
metadata:
  name: front
spec:
  selector:
    app: front
  ports:
    - port: 3000
      targetPort: 3000
```

   - **Deployment** `front`, `replicas: 2` : Kubernetes maintient **deux** pods du front en
     permanence ;
   - `selector.matchLabels` / `template.metadata.labels` : le Deployment reconnaît « ses » pods à
     leur étiquette `app: front` ; le Service utilise la même étiquette pour leur envoyer le trafic ;
   - `image: cours-front` : un nom générique, que Kustomize remplace par l'image versionnée ;
   - `STRAPI_URL: http://strapi:1337` : `strapi` est le nom du **Service** de Strapi, résolu par le
     DNS du cluster — comme le nom de service dans Compose ;
   - `secretKeyRef` : la valeur est lue dans le Secret `cours-secrets` au démarrage du pod ; le
     manifest ne contient qu'une référence ;
   - `readinessProbe` : un pod ne reçoit du trafic que lorsque `/` répond ;
   - `resources` : ce que le pod réserve (`requests`) et ce qu'il ne peut pas dépasser (`limits`) ;
   - **Service** `front` : une adresse stable, `front:3000`, devant les deux pods.

4. Ajoutez `front.yaml` à la liste des ressources de `k8s/kustomization.yaml` :

   ```yaml
   resources:
     - namespace.yaml
     - secret.yaml
     - postgres.yaml
     - strapi.yaml
     - front.yaml
   ```

   puis appliquez et ouvrez le site :

   ```bash
   kubectl apply -k k8s/
   kubectl -n cours get pods
   kubectl -n cours port-forward svc/front 3000:3000
   ```

   > ✅ **Vérifiez :** http://localhost:3000 affiche les 6 cours. Capture : `captures/site-k8s.png`.

5. **Expériences** (le port-forward peut se couper quand un pod disparaît : relancez-le) :

   ```bash
   kubectl -n cours delete pod <nom-d-un-pod-front>   # nom lu dans « get pods »
   kubectl -n cours get pods                          # un nouveau pod est déjà là
   kubectl -n cours delete pod postgres-0
   kubectl -n cours get pods -w                       # postgres-0 revient
   ```

   > ✅ **Vérifiez :** après le retour de `postgres-0`, le site affiche toujours les 6 cours.

   Enfin, augmentez le nombre de pods du front **à la main** — retenez cette commande, elle
   resservira en partie 3 :

   ```bash
   kubectl -n cours scale deploy/front --replicas=3
   kubectl -n cours get pods
   ```

6. Commitez :

   ```bash
   git add k8s
   git commit -m "Déploie le front sur Kubernetes"
   git push
   ```

> **Bloqué ?** `scripts/rattrapage.sh 2` pose `k8s/front.yaml` et l'ajoute à
> `kustomization.yaml`. **Signalez-le dans `REPONSES.md`.**

➡️ Répondez à **Q4 à Q7**.

## Partie 3 — GitOps avec Argo CD

Jusqu'ici, c'est vous qui lancez `kubectl apply`. Avec **GitOps**, l'état voulu vit dans Git et un
agent installé **dans** le cluster, Argo CD, le compare en permanence à l'état réel et corrige les
écarts. Personne ne pousse vers le cluster : c'est lui qui **tire** depuis Git.

1. Installez Argo CD (version v3.6.3) :

   ```bash
   scripts/install-argocd.sh
   ```

   Le script installe Argo CD dans l'espace de noms `argocd`, attend ses pods (2 à 5 minutes),
   règle la lecture de Git à **30 secondes** (au lieu de 3 minutes) et affiche le mot de passe
   `admin`. Ouvrez l'interface :

   ```bash
   kubectl -n argocd port-forward svc/argocd-server 8080:443
   ```

   puis https://localhost:8080 : acceptez le certificat, connectez-vous en `admin`.

2. Créez `argocd/application.yaml` avec ce contenu, en **remplaçant `<vous>` par votre compte
   GitHub** :

<!-- solution: partie-3/argocd/application.yaml -->
```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: cours
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/<vous>/devops2-tp5.git
    targetRevision: main
    path: k8s
  destination:
    server: https://kubernetes.default.svc
    namespace: cours
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
```

   - `kind: Application` : un objet d'Argo CD, rangé dans l'espace de noms `argocd` ;
   - `source` : **où lire** l'état voulu — votre fork, branche `main`, dossier `k8s/` (Argo CD
     comprend `kustomization.yaml` tout seul) ;
   - `destination` : **où l'appliquer** — ce cluster-ci (`kubernetes.default.svc`), espace de noms
     `cours` ;
   - `syncPolicy.automated` : Argo CD applique sans attendre de clic ; `prune` supprime du cluster
     ce qui a disparu de Git ; `selfHeal` annule toute modification faite à la main sur le cluster.

3. Commitez, poussez, puis déclarez l'application au cluster :

   ```bash
   git add argocd
   git commit -m "Déclare l'application Argo CD"
   git push
   kubectl apply -f argocd/application.yaml
   ```

   > C'est **le dernier `kubectl apply`** du TP : à partir d'ici, tout changement passe par Git.

   > ✅ **Vérifiez :** dans l'interface, l'application `cours` est **Synced** et **Healthy**. Cliquez
   > dessus : l'arbre montre les Deployments, leurs ReplicaSets et leurs Pods, les Services, le
   > StatefulSet et son volume. Argo CD a **adopté** les objets créés en partie 2.
   > Capture : `captures/argocd-arbre.png`.

4. **Dérive.** Refaites le geste de la partie 2 :

   ```bash
   kubectl -n cours scale deploy/front --replicas=3
   kubectl -n cours get pods
   ```

   > ✅ **Vérifiez :** en quelques secondes, Argo CD ramène le front à **2** pods : Git dit 2.
   > L'onglet *Events* de l'application le montre. Capture : `captures/argocd-selfheal.png`.

   Variante : `kubectl -n cours delete svc front` — le Service réapparaît.

5. **Changer par Git.** Dans `k8s/front.yaml`, passez `replicas: 2` à `replicas: 3`, puis :

   ```bash
   git commit -am "Passe le front à 3 répliques"
   git push
   ```

   > ✅ **Vérifiez :** en une à deux minutes (Argo CD relit Git toutes les 30 s, puis le pod
   > démarre), `kubectl -n cours get pods` montre 3 pods du front. Vous n'avez rien appliqué : le
   > cluster suit Git.

> **Bloqué ?** `scripts/rattrapage.sh 3` pose `argocd/application.yaml` avec l'adresse de votre
> fork. **Signalez-le dans `REPONSES.md`.**

➡️ Répondez à **Q8 à Q10**.

## Partie 4 — Release de bout en bout

Il reste à **livrer** : construire l'image du front, la publier avec un numéro de version, et
écrire ce numéro dans `k8s/` pour qu'Argo CD la déploie. Le déclencheur : un **tag Git** `vX.Y.Z`.

1. Créez `.github/workflows/release.yml` avec ce contenu :

<!-- solution: partie-4/.github/workflows/release.yml -->
```yaml
name: Release
on:
  push:
    tags: ["v*.*.*"]

permissions:
  contents: read

jobs:
  ci:
    uses: ./.github/workflows/ci.yml

  image:
    needs: ci
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    outputs:
      image: ${{ steps.nom.outputs.image }}
    steps:
      - uses: actions/checkout@v7
      - id: nom
        run: echo "image=ghcr.io/${GITHUB_REPOSITORY_OWNER,,}/cours-front:${GITHUB_REF_NAME#v}" >> "$GITHUB_OUTPUT"
      - uses: docker/login-action@v4
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - uses: docker/build-push-action@v7
        with:
          context: frontend
          target: runner
          push: true
          tags: ${{ steps.nom.outputs.image }}

  livrer:
    needs: image
    runs-on: ubuntu-latest
    permissions:
      contents: write
    steps:
      - uses: actions/checkout@v7
        with:
          ref: main
      - working-directory: k8s
        run: kustomize edit set image cours-front=${{ needs.image.outputs.image }}
      - run: |
          git config user.name "github-actions[bot]"
          git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
          git commit -am "Livre ${{ needs.image.outputs.image }}"
          git push origin main
```

   - `on.push.tags` : le workflow ne tourne que sur un tag de version (`v0.3.0`…), **jamais** sur
     un simple push ;
   - job `ci` : réutilise `ci.yml` (grâce à son `workflow_call`) ;
   - `needs` : l'ordre des jobs. `image` attend que `ci` soit vert, `livrer` attend `image` : un
     test rouge bloque toute la suite ;
   - `permissions` : le jeton `GITHUB_TOKEN`, créé par GitHub pour ce run (aucun secret à
     configurer), est en **lecture seule** pour tout le workflow ; chaque job qui doit écrire
     reçoit **seulement** le droit dont il a besoin (`packages: write`, `contents: write`) ;
   - étape `nom` : calcule le nom de l'image. `${GITHUB_REPOSITORY_OWNER,,}` met votre compte en
     **minuscules** (GHCR refuse les majuscules), `${GITHUB_REF_NAME#v}` transforme `v0.3.0` en
     `0.3.0`. `outputs` transmet ce nom au job `livrer` ;
   - `docker/login-action` puis `docker/build-push-action` : construit l'image `runner` de
     `frontend/Dockerfile` et la pousse sur `ghcr.io` ;
   - job `livrer` : `kustomize edit set image` réécrit la ligne `images` de
     `k8s/kustomization.yaml`, puis le bot `github-actions[bot]` commite et pousse sur `main`.
     **La CI ne touche jamais au cluster.**

   Commitez et poussez :

   ```bash
   git add .github/workflows/release.yml
   git commit -m "Ajoute la livraison sur tag"
   git push
   ```

2. **Un changement visible.** Dans `frontend/app/page.tsx`, remplacez le titre
   `Les cours du module DevOps 2` par `Les cours DevOps 2 — livrés par GitOps`, puis :

   ```bash
   git commit -am "Change le titre du site"
   git push
   ```

   > ✅ **Vérifiez :** la CI est verte… et le site (port-forward `svc/front 3000:3000`) affiche
   > **toujours l'ancien titre**.

3. **Livrez la version 0.3.0** :

   ```bash
   git tag v0.3.0
   git push origin v0.3.0
   ```

   > ✅ **Vérifiez :** onglet **Actions** → le run *Release* enchaîne `ci`, `image`, `livrer`, tous
   > verts (environ 4 minutes). Capture du graphe des jobs : `captures/release-verte.png`.

   L'image est publiée dans votre registre : page de votre profil GitHub → onglet **Packages** →
   `cours-front`. Publiée depuis un dépôt public, elle est **publique** : vérifiez-le sur sa page
   (mention *Public*). Si elle est privée : *Package settings* → *Change visibility* → **Public**.

   > **Pourquoi ?** minikube télécharge l'image sans identifiant. Si le package est privé, les
   > nouveaux pods restent en `ImagePullBackOff` (voir Q15).

   Récupérez le commit du bot **avant tout nouveau commit** :

   ```bash
   git pull --rebase
   git log -1
   ```

   > ✅ **Vérifiez :**
   > - `git log -1` montre un commit de `github-actions[bot]`, « Livre
   >   ghcr.io/<vous>/cours-front:0.3.0 » (votre compte en minuscules) ;
   > - dans Argo CD, les pods du front sont remplacés un par un (*rolling update*) ;
   > - `kubectl -n cours get deploy front -o jsonpath='{..image}'` affiche
   >   `ghcr.io/<vous>/cours-front:0.3.0` ;
   > - le site affiche le nouveau titre. Capture : `captures/site-v0.3.0.png`.

4. **Une release bloquée.** Cassez de nouveau le tri et tentez de livrer :

   ```bash
   sed -i 's/a\.session - b\.session/b.session - a.session/' frontend/lib/cours.ts
   git commit -am "Casse le tri avant une release"
   git push
   git tag v0.3.1
   git push origin v0.3.1
   ```

   > ✅ **Vérifiez :** le run *Release* est rouge sur `ci` ; `image` et `livrer` sont **ignorés**
   > (*skipped*) ; le cluster reste en 0.3.0. Capture : `captures/release-bloquee.png`.

   Réparez : `git revert --no-edit HEAD && git push`.

5. **Revenir en arrière.** Le titre de la 0.3.0 ne plaît pas : on revient à la version précédente,
   par Git.

   ```bash
   git pull --rebase
   git log --oneline k8s/kustomization.yaml       # repérez le commit « Livre … 0.3.0 »
   git revert --no-edit <identifiant-du-commit>
   git push
   ```

   > ✅ **Vérifiez :** en une à deux minutes, Argo CD redéploie
   > `ghcr.io/wissemwis/devops2-tp5-front:0.2.0` et le site retrouve l'ancien titre.

   > **Et le bouton *Rollback* d'Argo CD ?** Il redéploie une version précédente sans toucher à
   > Git ; avec la synchronisation automatique, Argo CD le refuse (Git dirait autre chose quelques
   > secondes plus tard). En GitOps, la source de vérité est Git : on y revient par un commit.

> **Bloqué ?** `scripts/rattrapage.sh 4` pose `release.yml`. **Signalez-le dans `REPONSES.md`.**

➡️ Répondez à **Q11 à Q15**.

## Partie 5 — Synthèse

➡️ Répondez à **Q16 et Q17**.

Pour finir, commitez vos réponses et vos captures :

```bash
git add REPONSES.md captures/
git commit -m "Ajoute les réponses et les captures du TP5"
git push
```

---

## Livrables

Sur votre fork, branche `main` :

1. les **commits demandés** (parties 1 à 5), le commit du bot et le commit de retour en arrière ;
2. les fichiers `.github/workflows/ci.yml`, `.github/workflows/release.yml`, `k8s/front.yaml` et
   `argocd/application.yaml` ;
3. les tags `v0.3.0` et `v0.3.1`, et leurs runs dans l'onglet *Actions* ;
4. `REPONSES.md` complété ;
5. un dossier `captures/` contenant :
   - `captures/ci-vert.png` et `captures/ci-rouge.png` (partie 1) ;
   - `captures/site-k8s.png` (partie 2) ;
   - `captures/argocd-arbre.png` et `captures/argocd-selfheal.png` (partie 3) ;
   - `captures/release-verte.png`, `captures/site-v0.3.0.png` et `captures/release-bloquee.png`
     (partie 4).

## Pièges fréquents

- **Aucun run dans l'onglet *Actions*** : les workflows du fork ne sont pas activés (partie 0), ou
  le fichier n'est pas dans `.github/workflows/`.
- **`denied: installation not allowed to Write organization package` ou `invalid reference format`
  au push de l'image** : le nom d'image contient des majuscules ; vérifiez `${GITHUB_REPOSITORY_OWNER,,}`.
- **Job `livrer` : `Permission denied` / `403` au `git push`** : `permissions: contents: write`
  manque, ou une règle de protection de branche bloque `main`. Ne protégez pas `main` pour ce TP.
- **Pods en `ImagePullBackOff`** : le package `cours-front` est privé (partie 4, étape 3),
  ou le nom d'image est faux. `kubectl -n cours describe pod <pod>` donne la raison exacte.
- **Pods en `Pending`** : minikube manque de mémoire. `minikube stop`, puis
  `minikube start --cpus 2 --memory 6g` si votre poste le permet.
- **Strapi en `CrashLoopBackOff` au tout premier démarrage** : normal pendant que PostgreSQL
  démarre ; il se stabilise seul. S'il persiste : `kubectl -n cours logs deploy/strapi`.
- **Argo CD : `repository not found` ou application `Unknown`** : `repoURL` pointe vers le dépôt
  d'origine ou contient encore `<vous>` ; corrigez, poussez, puis `kubectl apply -f argocd/application.yaml`.
- **Le port-forward s'arrête** (`lost connection to pod`) : le pod visé a été remplacé ; relancez
  la commande.
- **Le site affiche une ancienne version, ou ne change pas après une livraison**, ou
  **`unable to listen on port 3000`** (ou 1337, 8080) : un autre programme utilise déjà ce port sur
  votre poste — souvent la stack d'un TP précédent (`docker ps` pour la voir). Arrêtez-la, ou
  choisissez un autre port local, par exemple `kubectl -n cours port-forward svc/front 3001:3000`,
  puis ouvrez http://localhost:3001.
- **Sous Windows, `$'\r': command not found` en lançant un script** : le dépôt a été cloné avec des
  fins de ligne Windows. Le fichier `.gitattributes` l'évite ; si besoin, re-clonez le dépôt.
- **`git push` refusé (`fetch first`) après une release** : le bot a poussé un commit sur `main`.
  Faites `git pull --rebase`, puis poussez de nouveau. (Un simple `git pull` peut s'arrêter sur
  « Need to specify how to reconcile divergent branches » ou ouvrir un éditeur.)

## Commandes utiles

```bash
kubectl -n cours get pods                                  # l'état des pods
kubectl -n cours describe pod <pod>                        # pourquoi un pod ne démarre pas
kubectl -n cours logs deploy/front                         # les logs du front (idem strapi)
kubectl -n cours port-forward svc/front 3000:3000          # le site : http://localhost:3000
kubectl -n cours port-forward svc/strapi 1337:1337         # l'API et l'admin Strapi
kubectl -n argocd port-forward svc/argocd-server 8080:443  # Argo CD : https://localhost:8080
kubectl -n argocd get application cours                    # l'état de l'application Argo CD
minikube stop                                              # tout arrêter (rien n'est perdu)
minikube start                                             # tout relancer : la stack et Argo CD repartent
minikube delete                                            # tout effacer pour recommencer à zéro
```
