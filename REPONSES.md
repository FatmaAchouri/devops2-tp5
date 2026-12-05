# TP5 — Réponses

**Nom Prénom : Fatma Achouri**

Aucun script `scripts/rattrapage.sh` n'a été utilisé.

## Partie 1 — Intégration continue

**Q1.** Mettez en correspondance le job Jenkins `site-cours-ci` de la séance 6 et `ci.yml` : qu'est-ce qui remplace *Provide Node & npm*, l'étape shell, la publication JUnit ? Qui fournit la machine qui exécute le job ?

**Réponse :**

- `actions/setup-node@v7` avec `node-version: 22` remplace l'étape *Provide Node & npm* de Jenkins.
- Les commandes `npm ci`, `npm run lint` et `npm run test:unit` remplacent les étapes shell.
- La publication JUnit n'est pas présente dans notre workflow : les résultats des tests sont affichés directement dans les logs GitHub Actions.
- La machine est fournie par GitHub grâce à `runs-on: ubuntu-latest`. C'est un runner Ubuntu hébergé par GitHub.

**Q2.** À quoi sert `cache: npm` ? Pourquoi `npm ci` et pas `npm install` en intégration continue ?

**Réponse :**

`cache: npm` permet de conserver en cache les dépendances npm afin d'accélérer les exécutions suivantes du workflow.

On utilise `npm ci` car cette commande installe exactement les versions définies dans `package-lock.json`. Elle garantit des installations reproductibles et supprime les dépendances déjà présentes avant l'installation. Contrairement à `npm install`, elle ne modifie pas le fichier lock.

**Q3.** Le run rouge est apparu *après* le push. Que faudrait-il configurer sur GitHub pour qu'un code rouge ne puisse jamais arriver sur `main` ?

**Réponse :**

Il faut configurer une règle de protection de la branche `main` (*Branch protection rules* ou *Rulesets*).

On peut notamment :
- Interdire les push directs sur `main`.
- Exiger une Pull Request pour intégrer du code.
- Exiger la réussite des vérifications CI avant de fusionner la Pull Request.

Ainsi, un code dont les tests échouent ne pourra pas être fusionné dans `main`.

## Partie 2 — Kubernetes

**Q4.** Deployment ou Service : lequel crée les pods, lequel leur donne une adresse ? Pourquoi le front joint-il `http://strapi:1337` et pas l'IP d'un pod ?

**Réponse :**

Le Deployment gère la création et le maintien du nombre souhaité de Pods. Le Service fournit une adresse réseau stable et permet d'accéder aux Pods associés.

Le front utilise `http://strapi:1337` car `strapi` est le nom du Service Kubernetes. Le DNS interne de Kubernetes résout automatiquement ce nom vers le Service.

L'adresse IP d'un Pod peut changer lorsqu'il est supprimé et recréé. Le Service évite donc de dépendre directement de cette adresse.

**Q5.** Qu'avez-vous observé au démarrage de Strapi, sans `depends_on` ? Pourquoi cela finit-il par fonctionner ? À quoi sert la `readinessProbe` ?

**Réponse :**

Au démarrage, Strapi a mis du temps à devenir opérationnel et a connu des redémarrages. Cela s'explique par le fait que les différents composants ne deviennent pas forcément disponibles au même moment.

Kubernetes maintient les Pods et les redémarre en cas de problème. Lorsque PostgreSQL et Strapi sont finalement prêts, l'application fonctionne normalement.

La `readinessProbe` vérifie si le conteneur est prêt à recevoir du trafic. Tant que cette vérification échoue, le Pod n'est pas considéré comme disponible par le Service.

**Q6.** Après `kubectl delete pod` sur un pod du front, puis sur `postgres-0`, que s'est-il passé ? Pourquoi les cours ont-ils survécu ?

**Réponse :**

Après la suppression d'un Pod du front, le Deployment a automatiquement créé un nouveau Pod pour maintenir le nombre de répliques souhaité.

Après la suppression de `postgres-0`, le StatefulSet a recréé le Pod PostgreSQL.

Les cours ont survécu car les données PostgreSQL sont stockées dans un volume persistant PVC. La suppression du Pod ne supprime donc pas les données conservées dans ce volume.

**Q7.** Le Secret est-il chiffré (`kubectl -n cours get secret cours-secrets -o yaml`) ? Quel est le risque d'un Secret commité dans un dépôt public ? Citez une solution.

**Réponse :**

Non. Par défaut, les valeurs d'un Secret Kubernetes sont encodées en Base64, mais cet encodage n'est pas un chiffrement.

Si un Secret est commité dans un dépôt public, n'importe qui peut récupérer les valeurs sensibles, comme les mots de passe.

Une solution consiste à utiliser un gestionnaire de secrets comme HashiCorp Vault ou un système de chiffrement des Secrets Kubernetes avec un KMS. Il faut également éviter de commiter les informations sensibles dans Git.

## Partie 3 — GitOps

**Q8.** Push ou pull : qui applique les manifests sur le cluster ? Pourquoi la CI n'a-t-elle besoin d'aucun accès au cluster, ni votre poste d'aucune connexion entrante ?

**Réponse :**

C'est Argo CD qui utilise le modèle Pull. Il surveille le dépôt Git et récupère périodiquement l'état souhaité pour l'appliquer au cluster Kubernetes.

La CI n'a donc pas besoin d'accéder directement au cluster : elle vérifie le code et met à jour les fichiers dans Git.

Argo CD initie lui-même les connexions vers Git et travaille depuis le cluster. Il n'est donc pas nécessaire d'ouvrir une connexion entrante depuis Internet vers notre poste ou notre cluster.

**Q9.** Après `kubectl scale … --replicas=3`, que s'est-il passé ? Dans quel cas `selfHeal` est-il précieux, dans quel cas est-il gênant ?

**Réponse :**

Après avoir exécuté `kubectl scale deployment front --replicas=3`, Argo CD a détecté une différence entre l'état réel du cluster et l'état défini dans Git.

Grâce à `selfHeal: true`, Argo CD a automatiquement rétabli le nombre de répliques à 2, conformément au manifeste Git.

Le mécanisme Self-Heal est précieux pour corriger les modifications manuelles non autorisées et maintenir la cohérence du cluster.

Il peut être gênant lorsqu'un administrateur souhaite effectuer temporairement une modification directement sur le cluster, car Argo CD risque de l'annuler automatiquement.

**Q10.** Pourquoi a-t-on réglé l'intervalle de lecture de Git à 30 s ? Comment Argo CD serait-il prévenu d'un commit en entreprise ?

**Réponse :**

L'intervalle de 30 secondes permet à Argo CD de vérifier régulièrement les changements dans Git sans effectuer des vérifications trop fréquentes.

En entreprise, on peut configurer un webhook GitHub ou GitLab afin de notifier Argo CD immédiatement lorsqu'un nouveau commit est poussé.

Cela réduit le délai entre la modification du dépôt et la synchronisation du cluster.

## Partie 4 — Release de bout en bout

**Q11.** Après le push du nouveau titre sans tag, pourquoi le site n'a-t-il pas changé ? Distinguez intégration continue, livraison continue et déploiement continu.

**Réponse :**

Après le push du nouveau titre, la CI a exécuté les tests et a réussi. Cependant, aucune nouvelle image Docker n'a été construite et publiée, car le workflow Release est déclenché uniquement par un tag de version.

Les trois notions sont différentes :

- **Intégration continue (CI)** : vérifie automatiquement le code à chaque modification, notamment avec les tests et le lint.
- **Livraison continue (Continuous Delivery)** : prépare une version validée et déployable, mais une étape de déclenchement peut rester manuelle.
- **Déploiement continu (Continuous Deployment)** : déploie automatiquement chaque modification validée en production.

Dans notre TP, le déploiement de la nouvelle version est déclenché par un tag Git.

**Q12.** Décrivez la chaîne qui va du tag `v0.3.0` aux nouveaux pods en citant chaque job et qui fait quoi. Pourquoi le commit du bot ne relance-t-il aucun workflow ?

**Réponse :**

La chaîne de livraison fonctionne en plusieurs étapes :

1. Le tag `v0.3.0` déclenche le workflow Release.
2. Le job `ci` réutilise le workflow `ci.yml` pour exécuter les vérifications et les tests.
3. Le job `image`, exécuté uniquement si la CI réussit, construit l'image Docker du front et la publie sur GitHub Container Registry (GHCR), avec le tag `0.3.0`.
4. Le job `livrer` met à jour l'image dans `k8s/kustomization.yaml`, puis le bot GitHub Actions commit et pousse cette modification sur `main`.
5. Argo CD détecte le changement dans Git et synchronise automatiquement le cluster.
6. Kubernetes récupère la nouvelle image et met à jour les Pods du front.

Le commit du bot ne relance pas les workflows déclenchés par un push, car GitHub ignore normalement les événements déclenchés par le `GITHUB_TOKEN` utilisé par les workflows, afin d'éviter des boucles infinies.

J'ai vérifié que Kubernetes utilise bien l'image :

`ghcr.io/fatmaachouri/cours-front:0.3.0`

**Q13.** `v0.3.1` : quel job a échoué, lesquels ont été ignorés ? Pourquoi le cluster n'a-t-il pas bougé ?

**Réponse :**

Lors de la démonstration d'une release avec un code volontairement défectueux, le job `ci` doit échouer à cause de l'échec des tests unitaires.

Les jobs `image` et `livrer` sont alors ignorés, car ils dépendent de la réussite du job précédent grâce à la propriété `needs`.

Le cluster ne change pas, car aucune nouvelle image n'est construite ni publiée et aucun manifeste Kubernetes n'est modifié par le workflow.

**À confirmer après l'exécution réelle du tag `v0.3.1`.**

**Q14.** Rollback par `git revert` ou par le bouton *Rollback* d'Argo CD : pourquoi Git ? Que montre `git log --oneline k8s/kustomization.yaml` ?

**Réponse :**

Le rollback par Git est préférable dans une approche GitOps car Git reste la source de vérité du système.

Avec `git revert`, on crée un nouveau commit qui annule les changements d'un commit précédent sans supprimer l'historique. Argo CD détecte ensuite la modification et synchronise automatiquement le cluster.

La commande `git log --oneline k8s/kustomization.yaml` permet de consulter l'historique des commits ayant modifié le fichier `k8s/kustomization.yaml`, notamment le commit automatique du bot qui a livré la version `0.3.0`.

Cela permet de retrouver la modification à annuler et de garder un historique traçable.

**Q15.** Pourquoi `ImagePullBackOff` quand le package est privé ? Comment déployer depuis un registre privé ?

**Réponse :**

`ImagePullBackOff` apparaît lorsque Kubernetes n'arrive pas à récupérer une image depuis le registre. Si le package GHCR est privé, le cluster ne peut pas télécharger l'image sans authentification.

Pour déployer depuis un registre privé, on peut créer un Secret Kubernetes de type `docker-registry` contenant les informations d'authentification, puis le référencer avec `imagePullSecrets` dans le manifeste du Pod.

Dans notre TP, rendre le package GHCR public permet également à Minikube de récupérer l'image sans authentification particulière.

## Partie 5 — Synthèse

**Q16.** Comparez la séance 6 et ce TP (Jenkins / GitHub Actions, Ansible / Argo CD, Compose / Kubernetes, Nexus / GHCR) : un avantage de chaque côté. Kustomize ou Helm : lequel pour votre application, lequel pour installer Argo CD, et pourquoi ?

**Réponse :**

| Technologie | Séance 6 / approche précédente | TP5 / approche actuelle |
|---|---|---|
| Jenkins / GitHub Actions | Jenkins offre un contrôle important sur les pipelines et peut être hébergé localement. | GitHub Actions est intégré à GitHub et simplifie l'automatisation des workflows. |
| Ansible / Argo CD | Ansible permet d'automatiser la configuration et le déploiement de plusieurs machines. | Argo CD surveille Git et maintient automatiquement l'état souhaité du cluster. |
| Docker Compose / Kubernetes | Compose est simple et rapide pour lancer plusieurs services sur une seule machine. | Kubernetes apporte l'orchestration, la haute disponibilité et l'auto-réparation des Pods. |
| Nexus / GHCR | Nexus permet de gérer plusieurs types d'artefacts dans une infrastructure privée. | GHCR facilite la publication et la gestion des images Docker directement depuis GitHub. |

Pour notre application, Kustomize est adapté car il permet de gérer simplement les manifestes Kubernetes et de personnaliser les configurations sans multiplier les fichiers.

Pour installer Argo CD, Helm est adapté car il facilite l'installation et la configuration d'applications Kubernetes complexes à partir de charts.

**Q17.** Les tests E2E Playwright ne font pas partie de la chaîne. Où les placeriez-vous dans une chaîne GitOps ?

**Réponse :**

Je placerais les tests E2E Playwright après les tests unitaires et le lint, dans le pipeline CI.

Ils seraient exécutés sur une application de test démarrée dans un environnement temporaire ou de staging.

Si les tests E2E réussissent, le pipeline peut autoriser la construction et la publication de l'image Docker. En cas d'échec, la release est bloquée et aucune nouvelle version n'est déployée.

Cela permet de vérifier non seulement le fonctionnement des composants individuellement, mais aussi le comportement global de l'application du point de vue de l'utilisateur.

---
