# TP2 – Partie 1 : Pods, Deployments, Services, Volumes et Scheduling

**Auteur :** JACQUES Paul-André
**Formation :** Mastère Systèmes, Réseaux et Cloud Computing
**Date :** 04/12/2026
**Dépôt Git (manifests YAML) :** https://github.com/paulandre51/tp2-kubernetes

---

## Environnement

| Composant | Version |
|---|---|
| OS hôte | Windows 11 Education 26H2 |
| Docker Desktop / Engine | 4.101.0 / 29.10.1 (démon Linux sous WSL2) |
| Minikube | v1.39.0 (driver `docker`) |
| kubectl (client) | v1.36.1 |
| Kubernetes (cluster) | v1.37.0 |
| Runtime des nœuds | containerd 2.3.4 |
| Ressources Docker | 12 CPU / 7,6 Gio |

L'écart client 1.36 / serveur 1.37 reste dans la politique de compatibilité de Kubernetes (±1 version mineure).

---

## Partie 0 : Préparation du cluster

### Exercice 0.1 – Cluster multi-nœuds

**Commande de démarrage :**

```powershell
minikube start -p tp2 --nodes 2 --driver=docker --cpus=2 --memory=2200
```

Extrait de la sortie :

```
👍  Démarrage du nœud "tp2" primary control-plane dans le cluster "tp2"
📦  Préparation de Kubernetes v1.37.0 sur containerd 2.3.4...
🔗  Configuration de CNI (Container Networking Interface)...
🌟  Modules activés: storage-provisioner, default-storageclass
👍  Démarrage du nœud "tp2-m02" worker dans le cluster "tp2"
🌐  Options de réseau trouvées :
    ▪ NO_PROXY=192.168.58.2
🏄  Terminé ! kubectl est maintenant configuré pour utiliser "tp2" cluster [...]
```

Observations :

- Avec le driver `docker`, chaque nœud est un conteneur Docker (`tp2` et `tp2-m02`) placé sur un réseau bridge dédié `192.168.58.0/24`.
- Comme le cluster compte plusieurs nœuds, Minikube configure automatiquement un CNI (kindnet) pour router le trafic entre les Pods des deux nœuds.
- `NO_PROXY=192.168.58.2` exclut l'IP du control-plane du proxy, pour que le kubelet du worker joigne directement l'API Server lors du `kubeadm join`.

**État et adresses des nœuds :**

```powershell
kubectl get nodes -o wide
```

```
NAME      STATUS   ROLES           AGE   VERSION   INTERNAL-IP    OS-IMAGE                         KERNEL-VERSION                               CONTAINER-RUNTIME
tp2       Ready    control-plane   21m   v1.37.0   192.168.58.2   Debian GNU/Linux 12 (bookworm)   5.15.167.4-microsoft-standard-WSL2 (amd64)   containerd://2.3.4
tp2-m02   Ready    <none>          21m   v1.37.0   192.168.58.3   Debian GNU/Linux 12 (bookworm)   5.15.167.4-microsoft-standard-WSL2 (amd64)   containerd://2.3.4
```

Observations :

- Les deux nœuds sont `Ready` : chaque kubelet remonte son état à l'API Server et le plugin réseau est opérationnel.
- Le rôle `control-plane` vient simplement du label `node-role.kubernetes.io/control-plane`. `<none>` signifie que le worker n'a pas ce label.
- Les deux nœuds partagent le même noyau (celui de la VM WSL2) : ce sont des conteneurs isolés par des namespaces Linux, pas des machines virtuelles.

**Sous-réseau de Pods (podCIDR) par nœud :**

```powershell
kubectl get nodes -o "custom-columns=NOM:.metadata.name,PODCIDR:.spec.podCIDR,IP:.status.addresses[0].address"
```

```
NOM       PODCIDR         IP
tp2       10.244.0.0/24   192.168.58.2
tp2-m02   10.244.1.0/24   192.168.58.3
```

Observations :

- Le contrôleur `nodeipam` du Controller Manager découpe le réseau des Pods du cluster (`10.244.0.0/16`) en un /24 par nœud et l'écrit dans `spec.podCIDR`.
- Chaque nœud peut donc attribuer jusqu'à 254 IP de Pods sans se coordonner avec l'autre. L'IP d'un Pod indique directement sur quel nœud il tourne (`10.244.0.x` → `tp2`, `10.244.1.x` → `tp2-m02`).
- Il faut bien distinguer deux plans d'adressage : le réseau des **nœuds** (`192.168.58.0/24`, bridge Docker) et le réseau des **Pods** (`10.244.0.0/16`, géré par le CNI). Le CNI kindnet installe sur chaque nœud une route vers le podCIDR de l'autre nœud, via l'IP de ce nœud (par exemple `10.244.1.0/24 via 192.168.58.3`).

```
            Réseau des nœuds 192.168.58.0/24
   ┌─────────────────────┐        ┌─────────────────────┐
   │ tp2  192.168.58.2   │◄──────►│ tp2-m02 192.168.58.3│
   │ Pods 10.244.0.0/24  │        │ Pods 10.244.1.0/24  │
   └─────────────────────┘        └─────────────────────┘
     route 10.244.1.0/24            route 10.244.0.0/24
       via 192.168.58.3               via 192.168.58.2
```

**Composants du namespace kube-system :**

```powershell
kubectl get pods -n kube-system -o wide
```

```
NAME                          READY   STATUS    RESTARTS   AGE   IP             NODE
coredns-559f6c778d-49mkg      1/1     Running   0          84m   10.244.0.2     tp2
etcd-tp2                      1/1     Running   0          84m   192.168.58.2   tp2
kindnet-7rbhb                 1/1     Running   0          84m   192.168.58.3   tp2-m02
kindnet-ssjdk                 1/1     Running   0          84m   192.168.58.2   tp2
kube-apiserver-tp2            1/1     Running   0          84m   192.168.58.2   tp2
kube-controller-manager-tp2   1/1     Running   0          84m   192.168.58.2   tp2
kube-proxy-gp2zn              1/1     Running   0          84m   192.168.58.2   tp2
kube-proxy-ptcqf              1/1     Running   0          84m   192.168.58.3   tp2-m02
kube-scheduler-tp2            1/1     Running   0          84m   192.168.58.2   tp2
storage-provisioner           1/1     Running   0          84m   192.168.58.2   tp2
```

Observations :

- Seul **CoreDNS** a une IP prise dans le podCIDR du nœud `tp2` (`10.244.0.2`). C'est un Pod « normal », branché au réseau des Pods par le CNI.
- Tous les autres utilisent `hostNetwork: true` et partagent l'IP de leur nœud (`192.168.58.x`).
- `kindnet` et `kube-proxy` apparaissent **une fois par nœud** : ce sont des DaemonSets.
- Les composants du control-plane (suffixe `-tp2`) tournent uniquement sur le nœud `tp2`.

**Vérification du kubelet sur un nœud :**

```powershell
minikube -p tp2 ssh -- sudo systemctl status kubelet --no-pager
```

```
● kubelet.service - kubelet: The Kubernetes Node Agent
     Loaded: loaded (/lib/systemd/system/kubelet.service; disabled; preset: enabled)
    Drop-In: /etc/systemd/system/kubelet.service.d
             └─10-kubeadm.conf
     Active: active (running) since Fri 2026-12-04 09:31:41 UTC; 1h 24min ago
   Main PID: 1544 (kubelet)
     Memory: 59.8M
     CGroup: /docker/f8f047dc3cb5.../system.slice/kubelet.service
             └─1544 /var/lib/minikube/binaries/v1.37.0/kubelet --bootstrap-kube…
```

Observations :

- Le kubelet est une **unité systemd** (`kubelet.service`), avec le PID 1544, sur le nœud `tp2`.
- Sa configuration kubeadm est fournie par le drop-in `10-kubeadm.conf`.
- Le chemin de cgroup `/docker/<id>/...` confirme que le « nœud » est lui-même un conteneur Docker.

**Questions :**

**1. Associez chaque Pod de kube-system à un composant vu en cours.**

| Pod | Composant | Rôle | Placement |
|---|---|---|---|
| `kube-apiserver-tp2` | API Server | Point d'entrée unique du cluster (API REST) : il authentifie, valide et persiste les objets dans etcd | Pod statique, control-plane |
| `etcd-tp2` | etcd | Base clé-valeur distribuée qui stocke tout l'état du cluster | Pod statique, control-plane |
| `kube-scheduler-tp2` | Scheduler | Choisit un nœud pour chaque Pod qui n'en a pas encore (`spec.nodeName` vide) | Pod statique, control-plane |
| `kube-controller-manager-tp2` | Controller Manager | Fait tourner les boucles de contrôle (ReplicaSet, Deployment, Node, nodeipam…) | Pod statique, control-plane |
| `kube-proxy-xxxxx` (×2) | kube-proxy | Traduit les Services en règles iptables sur chaque nœud | DaemonSet, un par nœud |
| `kindnet-xxxxx` (×2) | Plugin réseau (CNI) | Attribue les IP des Pods et route les podCIDR entre les nœuds | DaemonSet, un par nœud |
| `coredns-xxxxxxxxxx-xxxxx` | DNS du cluster | Résout les noms des Services (`*.svc.cluster.local`) | Deployment |
| `storage-provisioner` | Addon Minikube | Crée automatiquement des PV pour la StorageClass `standard` | Pod simple, control-plane |

Les Pods suffixés `-tp2` sont des **Pods statiques** : le kubelet du control-plane les lance directement à partir des manifests du dossier `/etc/kubernetes/manifests`, avant même que l'API Server existe. Les composants du control-plane ont la même IP que le nœud (`192.168.58.2`), car ils utilisent `hostNetwork: true`. kube-proxy et kindnet aussi, puisqu'ils doivent manipuler la pile réseau du nœud lui-même.

**2. Quel Pod de kube-system correspond au plugin réseau (CNI) ? Pourquoi tourne-t-il sur chaque nœud, comme kube-proxy ?**

Le plugin réseau, ce sont les Pods `kindnet-xxxxx`. Ils sont déployés par un **DaemonSet**, qui garantit exactement une instance par nœud : chaque nouveau nœud en reçoit une automatiquement.

Ils tournent partout parce que leur travail est **local au nœud** :

- **kindnet** configure le réseau des Pods du nœud où il tourne : il installe la configuration CNI que le kubelet appelle à chaque création de Pod, et les routes vers les podCIDR des autres nœuds. Sans lui, un nœud reste `NotReady` et ses Pods n'ont pas d'IP.
- **kube-proxy** écrit dans le netfilter (iptables) du nœud les règles de NAT des Services. Un Pod doit pouvoir joindre un Service depuis n'importe quel nœud, donc chaque nœud doit porter ces règles.

**3. Le kubelet apparaît-il comme un Pod ? Vérification sur un nœud.**

Non. Le kubelet est un **service systemd** du nœud (un processus Linux classique), pas un Pod. C'est lui qui crée les Pods, en pilotant containerd via le CRI : il ne peut donc pas être lui-même un Pod. Il n'apparaît pas dans `kubectl get pods -A`, mais `systemctl status kubelet` sur le nœud le montre `active (running)`.

### Exercice 0.2 – Namespace de travail

**Création déclarative du namespace :**

```powershell
kubectl create namespace tp2 --dry-run=client -o yaml | Out-File -Encoding utf8 tp2/00-namespace.yaml
kubectl apply -f tp2/00-namespace.yaml
kubectl config set-context --current --namespace=tp2
kubectl config get-contexts
```

```
namespace/tp2 created
Context "tp2" modified.

CURRENT   NAME   CLUSTER   AUTHINFO   NAMESPACE
*         tp2    tp2       tp2        tp2
```

Le contexte actif `tp2` a maintenant `tp2` comme namespace par défaut : les commandes suivantes n'ont plus besoin de `-n tp2`.

**Question : où est stockée cette information ?**

Dans le fichier **kubeconfig** du client, `%USERPROFILE%\.kube\config` (`~/.kube/config` sous Linux). Le champ `namespace: tp2` est ajouté au **contexte** `tp2`, qui associe un cluster, un utilisateur et un namespace par défaut. C'est donc une préférence **côté client** : rien n'est modifié dans le cluster (ni dans l'API Server ni dans etcd). Un collègue connecté au même cluster continue de travailler dans `default`.

---

## Partie 1 : Impératif vs Déclaratif

### Exercice 1.1 – Générer un manifest

```powershell
kubectl run web --image=nginx:1.27 --dry-run=client -o yaml | Out-File -Encoding utf8 tp2/01-pod-web.yaml
kubectl create deployment web-deploy --image=nginx:1.27 --replicas=3 --dry-run=client -o yaml | Out-File -Encoding utf8 tp2/01-deploy-web.yaml
```

Avec `--dry-run=client`, kubectl construit l'objet **localement** sans rien envoyer à l'API Server, et `-o yaml` affiche le manifest correspondant. On obtient ainsi un squelette valide sans écrire de YAML à la main.

`tp2/01-pod-web.yaml` :

```yaml
apiVersion: v1
kind: Pod
metadata:
  labels:
    run: web
  name: web
spec:
  containers:
  - image: nginx:1.27
    name: web
    resources: {}
  dnsPolicy: ClusterFirst
  restartPolicy: Always
status: {}
```

`tp2/01-deploy-web.yaml` :

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  labels:
    app: web-deploy
  name: web-deploy
spec:
  replicas: 3
  selector:
    matchLabels:
      app: web-deploy
  strategy: {}
  template:
    metadata:
      labels:
        app: web-deploy
    spec:
      containers:
      - image: nginx:1.27
        name: nginx
        resources: {}
status: {}
```

Observations :

- On retrouve les quatre champs de tout objet Kubernetes : `apiVersion`, `kind`, `metadata` et `spec`. Le bloc `status: {}` est vide : c'est le cluster qui le remplit, jamais l'utilisateur.
- `kubectl run` pose le label `run: web` et `kubectl create deployment` pose `app: web-deploy`.
- Dans le Deployment, `selector.matchLabels` doit correspondre aux labels de `template.metadata.labels` : c'est ainsi que le Deployment (et son ReplicaSet) reconnaît ses Pods.

### Exercice 1.2 – Impératif vs déclaratif sur un même fichier

**Impératif (`create`) lancé deux fois :**

```
PS> kubectl create -f tp2/01-pod-web.yaml
pod/web created
PS> kubectl create -f tp2/01-pod-web.yaml
Error from server (AlreadyExists): error when creating "tp2/01-pod-web.yaml": pods "web" already exists
```

**Déclaratif (`apply`) après suppression du Pod :**

```
PS> kubectl delete pod web
pod "web" deleted from tp2 namespace
PS> kubectl apply -f tp2/01-pod-web.yaml
pod/web created
```

```
PS> kubectl apply -f tp2/01-pod-web.yaml
pod/web unchanged
```

`apply` est idempotent : si l'état décrit est déjà l'état réel, il ne fait rien.

> Remarque de diagnostic : une première version du fichier contenait des clés en double (`metadata:` imbriqué dans `metadata:`). L'API Server supprimait ce champ inconnu, si bien que la comparaison à trois (fichier / `last-applied-configuration` / état réel) voyait toujours une différence et `apply` répondait `configured` à chaque exécution. Après correction du YAML, on obtient bien `unchanged`. `kubectl diff -f` permet de repérer ce genre d'écart.

**Ajout du label `version: "1.27"` puis nouvel `apply` :**

```
PS> kubectl apply -f tp2/01-pod-web.yaml
pod/web configured
PS> kubectl get pod web --show-labels
NAME   READY   STATUS    RESTARTS   AGE     LABELS
web    1/1     Running   0          2m29s   run=web,version=1.27
```

Le Pod n'a pas été recréé : son AGE continue de courir et il n'a aucun redémarrage. L'API Server a simplement patché ses métadonnées, et le label a été ajouté sur l'objet existant.

**Questions :**

**Quelle est la différence de comportement entre les deux approches ?**

- `kubectl create -f` est **impératif** : c'est un ordre (« crée cet objet »). S'il existe déjà, l'API Server répond `409 AlreadyExists` et la commande échoue. Pour modifier l'objet, il faudrait une autre commande (`edit`, `label`, `replace`…).
- `kubectl apply -f` est **déclaratif** : on décrit l'**état souhaité** et kubectl fait converger l'état réel vers lui. À la première exécution, il crée l'objet (`created`). Si rien n'a changé, il ne fait rien (`unchanged`). Si le fichier a changé, il envoie un patch avec seulement la différence (`configured`). `apply` est donc **idempotent** : on peut le relancer autant de fois qu'on veut.
- Pour calculer cette différence, `apply` conserve la dernière configuration appliquée : c'est l'annotation `kubectl.kubernetes.io/last-applied-configuration`, ou un suivi des champs par l'API Server en mode server-side apply.

**Pourquoi l'approche déclarative est-elle recommandée en production ?**

- Le fichier devient la **source de vérité** : l'état du cluster se reconstruit à l'identique en relançant `apply`, par exemple dans un PRA ou pour monter un nouvel environnement.
- L'idempotence permet d'automatiser sans risque : un pipeline CI/CD ou un outil GitOps (Argo CD, Flux) peut relancer `apply` à chaque commit.
- On ne dépend plus de commandes tapées à la main, qui sont non reproductibles et non tracées. C'est le même principe que l'infrastructure as code (Ansible, Terraform).

**Quel est l'intérêt de versionner ces fichiers dans Git ?**

- **Historique et traçabilité** : on sait qui a changé quoi, quand et pourquoi (commit, auteur, message), ce qui est utile en audit.
- **Revue** : un changement passe par une merge request relue avant d'arriver en production.
- **Rollback** : on revient à une version connue avec `git revert` puis `kubectl apply`.
- **Base du GitOps** : le dépôt décrit l'état voulu, et un contrôleur synchronise automatiquement le cluster dessus.

## Partie 2 : Pods avancés
### Exercice 2.1 – Pod multi-containers et namespace réseau partagé

**Manifest `tp2/02-pod-sidecar.yaml` :**

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: web-sidecar
  labels:
    app: web-sidecar
spec:
  volumes:
  - name: html
    emptyDir: {}
  containers:
  - name: web
    image: nginx:1.27
    ports:
    - containerPort: 80
    volumeMounts:
    - name: html
      mountPath: /usr/share/nginx/html
  - name: writer
    image: busybox:1.36
    command: ["sh", "-c", "while true; do date > /html/index.html; sleep 5; done"]
    volumeMounts:
    - name: html
      mountPath: /html
```

Le volume `emptyDir` est déclaré une seule fois au niveau du Pod, puis monté dans chaque container (`volumeMounts`). Les chemins de montage peuvent être différents : `/usr/share/nginx/html` côté nginx et `/html` côté writer pointent vers le même répertoire sur le nœud.

**Commandes et sorties :**

```
PS> kubectl apply -f tp2/02-pod-sidecar.yaml
pod/web-sidecar created
PS> kubectl get pod web-sidecar -o wide
NAME          READY   STATUS    RESTARTS   AGE   IP           NODE
web-sidecar   2/2     Running   0          4s    10.244.1.4   tp2-m02
```

Depuis le container `writer` : interfaces, ports en écoute, puis deux appels à nginx via `localhost` espacés de 6 secondes.

```powershell
kubectl exec web-sidecar -c writer -- sh -c "ip addr; echo ----; netstat -tln; echo ----; wget -qO- localhost; sleep 6; wget -qO- localhost"
```

```
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536
    inet 127.0.0.1/8 scope host lo
2: eth0@if6: <BROADCAST,MULTICAST,UP,LOWER_UP,M-DOWN> mtu 1500
    link/ether e6:65:7a:80:9d:c9 brd ff:ff:ff:ff:ff:ff
    inet 10.244.1.4/24 brd 10.244.1.255 scope global eth0
----
Proto Recv-Q Send-Q Local Address           Foreign Address         State
tcp        0      0 0.0.0.0:80              0.0.0.0:*               LISTEN
tcp        0      0 :::80                   :::*                    LISTEN
----
Fri Dec  4 11:05:30 UTC 2026
Fri Dec  4 11:05:40 UTC 2026
```

Logs de chaque container :

```
PS> kubectl logs web-sidecar -c web
[...]
2026/12/04 11:05:28 [notice] 1#1: nginx/1.27.5
2026/12/04 11:05:28 [notice] 1#1: start worker processes
[... 12 worker processes ...]
127.0.0.1 - - [04/Dec/2026:11:05:34 +0000] "GET / HTTP/1.1" 200 29 "-" "Wget" "-"
127.0.0.1 - - [04/Dec/2026:11:05:40 +0000] "GET / HTTP/1.1" 200 29 "-" "Wget" "-"

PS> kubectl logs web-sidecar -c writer
(aucune sortie)
```

Observations :

- Le Pod a été planifié sur `tp2-m02`, et son IP `10.244.1.4` appartient bien au podCIDR de ce nœud (`10.244.1.0/24`).
- Depuis `writer` (busybox), on voit une seule interface `eth0` qui porte l'IP du Pod, et le port 80 en `LISTEN`, alors que c'est nginx qui l'ouvre dans l'autre container. C'est la preuve que le namespace réseau est partagé.
- `eth0@if6` : l'interface est une extrémité d'une **paire veth**. L'autre extrémité, d'index 6, se trouve dans le namespace réseau du nœud : c'est le « câble » posé par le CNI entre le Pod et le nœud.
- Les deux appels renvoient deux dates différentes : le contenu servi par nginx change, car `writer` réécrit `index.html` toutes les 5 secondes dans le volume `emptyDir` partagé.
- Les logs nginx montrent les requêtes venant de `127.0.0.1` : `writer` a bien joint nginx par la boucle locale du Pod. La réponse fait 29 octets, soit une ligne de date.
- Les logs de `writer` sont vides : `kubectl logs` ne lit que le stdout/stderr du container, et la sortie de `date` est redirigée vers le fichier.
- nginx démarre 12 workers : il compte les CPU visibles du noyau (12) et ignore les limites du container. C'est un piège classique quand on ne fixe pas `worker_processes` dans un container limité en CPU.

**Questions :**

**Pourquoi voit-on le port 80 en écoute depuis `writer`, alors que nginx tourne dans un autre container ?**

Tous les containers d'un Pod partagent le **même namespace réseau Linux**. À la création du Pod, le kubelet lance d'abord un container « pause » (le sandbox), qui crée et garde ce namespace réseau. Le CNI y configure ensuite l'interface `eth0` et l'IP du Pod. Les containers `web` et `writer` rejoignent ce namespace. Ils voient donc les mêmes interfaces, la même table de routage et les mêmes sockets : le `LISTEN :80` de nginx est visible depuis `writer`, qui peut le joindre via `localhost`. Leurs systèmes de fichiers, eux, restent séparés (namespaces mnt distincts) : seul le volume `emptyDir` est partagé.

**Combien d'adresses IP possède ce Pod ? Comparaison avec l'IP indiquée par Kubernetes.**

Une seule IP (plus la boucle locale `127.0.0.1`), portée par l'interface `eth0` du namespace réseau. C'est exactement l'IP affichée par `kubectl get pod -o wide`, prise dans le podCIDR du nœud qui héberge le Pod. L'IP appartient au **Pod**, pas à chacun de ses containers.

**Que se passe-t-il si deux containers d'un même Pod veulent écouter sur le même port ?**

Conflit : le second `bind()` échoue avec `Address already in use`, comme pour deux processus sur un même serveur Linux. Le container fautif plante et le kubelet le redémarre en boucle (`CrashLoopBackOff`). Dans un Pod, les ports se gèrent comme sur une seule machine.

**Que se passe-t-il si vous voulez 5 nginx mais 1 seul writer ? Qu'en déduisez-vous sur la « règle d'or » ?**

C'est impossible avec ce Pod : il est l'unité de scaling, et un Deployment de 5 replicas créerait 5 nginx **et** 5 writers. On en déduit la règle d'or : on ne regroupe dans un Pod que des containers **fortement couplés**, qui doivent vivre, scaler et être planifiés ensemble (un sidecar de logs ou de proxy, par exemple). Deux composants qui scalent indépendamment vont dans deux Pods (deux Deployments) distincts, reliés par un Service. Par défaut : **un processus principal par Pod**.
### Exercice 2.2 – Init container

**Manifest `tp2/03-pod-init.yaml` :**

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: web-init
  labels:
    app: web-init
spec:
  volumes:
  - name: html
    emptyDir: {}
  initContainers:
  - name: init-page
    image: busybox:1.36
    command: ["sh", "-c", "echo \"Bienvenue sur l'intranet\" > /work/index.html && sleep 10"]
    volumeMounts:
    - name: html
      mountPath: /work
  containers:
  - name: web
    image: nginx:1.27
    volumeMounts:
    - name: html
      mountPath: /usr/share/nginx/html
```

L'init container écrit la page dans le volume `emptyDir`, puis se termine. nginx ne démarre qu'après sa sortie en code 0, et sert alors cette page. Le `sleep 10` ralentit volontairement l'init pour qu'on puisse observer l'état `Init:0/1`.

Pour le cas d'échec, la commande de l'init est remplacée par :

```yaml
    command: ["sh", "-c", "echo 'Erreur : dependance injoignable' && exit 1"]
```

**Cas nominal : états successifs observés**

Terminal 2 (surveillance) :

```
PS> kubectl get pods -w
NAME          READY   STATUS            RESTARTS   AGE
web-init      0/1     Pending           0          0s
web-init      0/1     Init:0/1          0          0s
web-init      0/1     PodInitializing   0          11s
web-init      1/1     Running           0          11s
```

Terminal 1 :

```
PS> kubectl apply -f tp2/03-pod-init.yaml
pod/web-init created
PS> kubectl exec web-init -c web -- curl -s localhost
Bienvenue sur l'intranet
```

Observations :

- `Pending` : l'objet existe dans etcd, mais le Scheduler ne l'a pas encore affecté à un nœud, ou le kubelet n'a pas encore commencé à le créer.
- `Init:0/1` : le kubelet a lancé le sandbox et l'init container, qui travaille pendant environ 10 s (le `sleep 10`).
- `PodInitializing` à 11 s : l'init s'est terminé en code 0, et le kubelet démarre le container principal.
- `Running 1/1` : nginx sert la page générée par l'init, comme le confirme le `curl`.

**Cas d'échec de l'init container**

```
PS> kubectl apply -f tp2/03-pod-init.yaml
pod/web-init created
PS> kubectl logs web-init -c init-page
Erreur : dependance injoignable
PS> kubectl describe pod web-init
Status:           Pending
Node:             tp2-m02/192.168.58.3
IP:               10.244.1.6
Init Containers:
  init-page:
    State:          Terminated
      Reason:       Error
      Exit Code:    1
    Last State:     Terminated
      Reason:       Error
      Exit Code:    1
    Ready:          False
    Restart Count:  1
Containers:
  web:
    Container ID:
    State:          Waiting
      Reason:       PodInitializing
    Restart Count:  0
Conditions:
  Type                        Status
  PodReadyToStartContainers   True
  Initialized                 False
  Ready                       False
  PodScheduled                True
Events:
  Type     Reason     Age              From               Message
  Normal   Scheduled  10s              default-scheduler  Successfully assigned tp2/web-init to tp2-m02
  Normal   Pulled     9s (x2 over 9s)  kubelet            spec.initContainers{init-page}: Container image "busybox:1.36" already present on machine
  Normal   Created    8s (x2 over 9s)  kubelet            spec.initContainers{init-page}: Container created
  Normal   Started    8s (x2 over 9s)  kubelet            spec.initContainers{init-page}: Container started
  Warning  BackOff    8s               kubelet            spec.initContainers{init-page}: Back-off restarting failed container init-page in pod web-init_tp2(...)
```

Observations :

- L'init container se termine avec `Exit Code: 1` (`Reason: Error`) et le kubelet le relance (`Restart Count: 1`, `x2` dans les events), puis applique un délai d'attente croissant (`BackOff`). Dans `kubectl get pods`, cela s'affiche `Init:Error`, puis `Init:CrashLoopBackOff`.
- Le container `nginx` n'a **jamais été créé** : il n'a pas de `Container ID`, il est en `Waiting / PodInitializing` et son `Restart Count` vaut 0.
- La condition `Initialized` reste à `False`, donc `Ready` aussi : un Service n'enverrait aucun trafic à ce Pod.
- `kubectl logs -c init-page` affiche le message d'erreur de l'init. C'est le premier réflexe de diagnostic pour un Pod bloqué en `Init:`.
- Les events montrent la chaîne des responsabilités : `default-scheduler` choisit le nœud (`Scheduled`), puis le `kubelet` de `tp2-m02` tire l'image et crée les containers.

**Questions :**

**Quels statuts successifs avez-vous observés dans les deux cas ?**

- **Succès** : `Pending` → `Init:0/1` (l'init container tourne) → `PodInitializing` (l'init a fini avec le code 0 et les containers principaux démarrent) → `Running` `1/1`.
- **Échec** : `Pending` → `Init:0/1` → `Init:Error` (code de sortie non nul) → `Init:CrashLoopBackOff`. Comme `restartPolicy: Always`, le kubelet relance l'init container, avec un délai qui double à chaque échec (10 s, 20 s, 40 s… jusqu'à 5 min). Le Pod reste bloqué dans cette phase.

**Le container nginx a-t-il démarré lorsque l'init container échoue ?**

Non. Les init containers s'exécutent **séquentiellement** et chacun doit se terminer avec succès (code 0) avant que le suivant, puis les containers principaux, ne démarrent. Tant que l'init échoue, nginx n'est jamais lancé : le Pod reste en `0/1`, et un Service ne lui enverrait aucun trafic.

**Citez deux cas d'usage d'un init container en contexte infra.**

- **Attendre une dépendance** : boucler sur `nslookup` ou `nc -z` jusqu'à ce que la base de données ou un service d'annuaire réponde, avant de lancer l'application.
- **Préparer un volume** : corriger les droits (`chown`) d'un volume persistant, récupérer un contenu (`git clone` de la documentation, téléchargement d'une configuration ou d'un certificat) ou générer un fichier de configuration à partir de variables d'environnement.
- Autres exemples : appliquer un schéma de base de données (migration) avant le démarrage de l'API, régler un paramètre noyau (`sysctl`) dans un container privilégié.

## Partie 3 : Labels, sélecteurs et ReplicaSet
### Exercice 3.1 – Jouer avec les labels

**Création des 4 Pods (impératif) :**

```powershell
kubectl run pod-a --image=nginx:1.27 --labels="app=portal,env=dev,tier=frontend"
kubectl run pod-b --image=nginx:1.27 --labels="app=portal,env=prod,tier=frontend"
kubectl run pod-c --image=nginx:1.27 --labels="app=portal,env=prod,tier=backend"
kubectl run pod-d --image=nginx:1.27 --labels="app=monitoring,env=qa,tier=frontend"
```

**Requêtes :**

| # | Besoin | Commande | Type |
|---|---|---|---|
| 1 | Pods `portal` en `prod` | `kubectl get pods -l "app=portal,env=prod"` | equality-based |
| 2 | Environnement `dev` ou `qa` | `kubectl get pods -l "env in (dev,qa)"` | set-based |
| 3 | Pas des frontends | `kubectl get pods -l "tier,tier!=frontend"` (ou `-l "tier notin (frontend)"`) | equality-based (`!=`) / set-based (`notin`) |
| 4 | Une colonne par label | `kubectl get pods -L app,env,tier` | (affichage, pas un filtre) |

```
PS> kubectl get pods -l "app=portal,env=prod"
NAME    READY   STATUS    RESTARTS   AGE
pod-b   1/1     Running   0          14s
pod-c   1/1     Running   0          14s

PS> kubectl get pods -l "env in (dev,qa)"
NAME    READY   STATUS    RESTARTS   AGE
pod-a   1/1     Running   0          14s
pod-d   1/1     Running   0          13s

PS> kubectl get pods -l "tier!=frontend"
NAME          READY   STATUS                  RESTARTS      AGE
pod-c         1/1     Running                 0             14s
web           1/1     Running                 0             20m
web-init      0/1     Init:CrashLoopBackOff   6 (79s ago)   6m54s
web-sidecar   2/2     Running                 0             14m

PS> kubectl get pods -l "tier,tier!=frontend"
NAME    READY   STATUS    RESTARTS   AGE
pod-c   1/1     Running   0          14s

PS> kubectl get pods -l "tier notin (frontend)"
NAME          READY   STATUS                  RESTARTS      AGE
pod-c         1/1     Running                 0             14s
web           1/1     Running                 0             20m
web-init      0/1     Init:CrashLoopBackOff   6 (79s ago)   6m54s
web-sidecar   2/2     Running                 0             14m

PS> kubectl get pods -L app,env,tier
NAME          READY   STATUS                  RESTARTS      AGE     APP           ENV    TIER
pod-a         1/1     Running                 0             14s     portal        dev    frontend
pod-b         1/1     Running                 0             14s     portal        prod   frontend
pod-c         1/1     Running                 0             14s     portal        prod   backend
pod-d         1/1     Running                 0             13s     monitoring    qa     frontend
web           1/1     Running                 0             20m
web-init      0/1     Init:CrashLoopBackOff   6 (79s ago)   6m54s   web-init
web-sidecar   2/2     Running                 0             14m     web-sidecar
```

Observation : `tier!=frontend` et `tier notin (frontend)` renvoient aussi `web`, `web-init` et `web-sidecar`, qui n'ont **aucun** label `tier`. Pour Kubernetes, un Pod sans la clé satisfait la condition « différent de frontend ». Ajouter le terme d'existence `tier,` restreint le résultat aux seuls Pods qui portent ce label : on ne garde que `pod-c`.

**Modification d'un label existant :**

```
PS> kubectl label pod pod-a env=prod
error: 'env' already has a value (dev), and --overwrite is false
PS> kubectl label pod pod-a env=prod --overwrite
pod/pod-a labeled
PS> kubectl get pods -l tier -L app,env,tier
NAME    READY   STATUS    RESTARTS   AGE   APP          ENV    TIER
pod-a   1/1     Running   0          21s   portal       prod   frontend
pod-b   1/1     Running   0          21s   portal       prod   frontend
pod-c   1/1     Running   0          21s   portal       prod   backend
pod-d   1/1     Running   0          20s   monitoring   qa     frontend
```

**Suppression des 4 Pods par sélecteur :**

```
PS> kubectl delete pods -l "app in (portal,monitoring)"
pod "pod-a" deleted from tp2 namespace
pod "pod-b" deleted from tp2 namespace
pod "pod-c" deleted from tp2 namespace
pod "pod-d" deleted from tp2 namespace
```

**Questions :**

**Lesquelles de vos requêtes sont equality-based et lesquelles sont set-based ?**

- **Equality-based** (opérateurs `=`, `==`, `!=`) : la requête 1 (`app=portal,env=prod`, où la virgule vaut un ET logique) et la requête 3 sous la forme `tier!=frontend`.
- **Set-based** (opérateurs `in`, `notin`, existence `tier` ou `!tier`) : la requête 2 (`env in (dev,qa)`, qui exprime un OU impossible à écrire en equality-based) et la requête 3 sous la forme `tier notin (frontend)`.
- Piège : `tier!=frontend` et `tier notin (frontend)` renvoient aussi les Pods qui **n'ont pas** de label `tier` (par exemple `web` ou `web-sidecar`). Le terme d'existence `tier,` limite la recherche aux Pods qui portent ce label.
- La requête 4 (`-L`) ne filtre rien : elle ajoute une colonne par label à l'affichage.

**Pourquoi faut-il une option particulière pour modifier un label existant ?**

Par sécurité. Les labels ne sont pas décoratifs : c'est par eux que les Services, ReplicaSets et Deployments retrouvent leurs Pods. Écraser un label par erreur peut retirer un Pod d'un Service (il ne reçoit plus de trafic) ou le détacher de son ReplicaSet (qui en recrée alors un autre). `kubectl label` refuse donc par défaut d'écraser une valeur existante (`already has a value`) et impose `--overwrite` pour confirmer que la modification est voulue.
### Exercice 3.2 – ReplicaSet et self-healing

**Manifest `tp2/04-replicaset.yaml` :**

```yaml
apiVersion: apps/v1
kind: ReplicaSet
metadata:
  name: portal-rs
  labels:
    app: portal-rs
spec:
  replicas: 3
  selector:
    matchLabels:
      app: portal-rs
  template:
    metadata:
      labels:
        app: portal-rs
    spec:
      containers:
      - name: nginx
        image: nginx:1.27
        ports:
        - containerPort: 80
```

Les trois champs essentiels sont `replicas` (l'état souhaité), `selector` (comment le ReplicaSet reconnaît « ses » Pods) et `template` (le modèle des Pods à créer). Les labels du template doivent correspondre au sélecteur, sinon l'API Server refuse l'objet.

**Création :**

```
PS> kubectl apply -f tp2/04-replicaset.yaml
replicaset.apps/portal-rs created
PS> kubectl get rs portal-rs
NAME        DESIRED   CURRENT   READY   AGE
portal-rs   3         3         3       1s
PS> kubectl get pods -l app=portal-rs -o wide
NAME              READY   STATUS    RESTARTS   AGE   IP            NODE
portal-rs-ghtkn   1/1     Running   0          1s    10.244.1.10   tp2-m02
portal-rs-sb6fb   1/1     Running   0          1s    10.244.1.11   tp2-m02
portal-rs-zh8cg   1/1     Running   0          1s    10.244.0.4    tp2
PS> kubectl get pod portal-rs-ghtkn -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}'
ReplicaSet/portal-rs
```

Les Pods sont nommés `<nom du ReplicaSet>-<suffixe aléatoire>` et répartis sur les deux nœuds par le Scheduler. Chacun porte une `ownerReference` vers `ReplicaSet/portal-rs` : c'est ce lien de propriété qui permet la suppression en cascade.

**Expérience 1 – Suppression d'un Pod :**

```
PS> kubectl delete pod portal-rs-ghtkn --wait=false
pod "portal-rs-ghtkn" deleted from tp2 namespace
PS> kubectl get pods -l app=portal-rs
NAME              READY   STATUS    RESTARTS   AGE
portal-rs-48hmz   1/1     Running   0          2s
portal-rs-sb6fb   1/1     Running   0          3s
portal-rs-zh8cg   1/1     Running   0          3s
```

Un nouveau Pod, `portal-rs-48hmz`, remplace immédiatement celui qui a été supprimé : on revient à 3 replicas. Le Pod remplaçant porte un **nouveau nom** et obtiendra une nouvelle IP : un Pod n'est jamais « réparé », il est remplacé.

**Expérience 2 – Pod isolé portant le label `app: portal-rs` :**

```
PS> kubectl run intrus --image=nginx:1.27 --labels=app=portal-rs
pod/intrus created
PS> kubectl get pods -l app=portal-rs
NAME              READY   STATUS    RESTARTS   AGE
portal-rs-48hmz   1/1     Running   0          12s
portal-rs-sb6fb   1/1     Running   0          13s
portal-rs-zh8cg   1/1     Running   0          13s
PS> kubectl get pod intrus
Error from server (NotFound): pods "intrus" not found
```

Le Pod `intrus` est supprimé quasi instantanément par le ReplicaSet.

**Expérience 3 – Retrait du label `app` d'un Pod du ReplicaSet :**

```
PS> kubectl label pod portal-rs-48hmz app-
pod/portal-rs-48hmz unlabeled
PS> kubectl get pods -L app
NAME              READY   STATUS    RESTARTS   AGE   APP
portal-rs-48hmz   1/1     Running   0          23s
portal-rs-j68b4   1/1     Running   0          3s    portal-rs
portal-rs-sb6fb   1/1     Running   0          24s   portal-rs
portal-rs-zh8cg   1/1     Running   0          24s   portal-rs
PS> kubectl get rs portal-rs
NAME        DESIRED   CURRENT   READY   AGE
portal-rs   3         3         3       24s
PS> kubectl get pod portal-rs-48hmz -o jsonpath='{.metadata.ownerReferences}'
(vide : plus de propriétaire)
PS> kubectl exec portal-rs-48hmz -- curl -s -o /dev/null -w '%{http_code}' localhost
200
```

Le Pod `portal-rs-48hmz` continue de tourner et de répondre (HTTP 200), mais il n'appartient plus au ReplicaSet : son `ownerReference` a été retirée. Le ReplicaSet ne compte plus que 2 Pods correspondant à son sélecteur, et il en crée un nouveau (`portal-rs-j68b4`).

**Historique des actions du contrôleur (events du ReplicaSet) :**

```
PS> kubectl get events --field-selector involvedObject.name=portal-rs --sort-by=.lastTimestamp
LAST SEEN   TYPE     REASON             OBJECT                 MESSAGE
25s         Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-ghtkn
25s         Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-zh8cg
25s         Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-sb6fb
24s         Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-48hmz   ← expérience 1
15s         Normal   SuccessfulDelete   replicaset/portal-rs   Deleted pod: intrus            ← expérience 2
4s          Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-j68b4   ← expérience 3
```

**Nettoyage :**

```
PS> kubectl delete rs portal-rs
replicaset.apps "portal-rs" deleted from tp2 namespace
PS> kubectl delete pod portal-rs-48hmz
pod "portal-rs-48hmz" deleted from tp2 namespace
```

La suppression du ReplicaSet entraîne celle de ses Pods (cascade via les `ownerReferences`). Le Pod orphelin `portal-rs-48hmz`, qui n'a plus de propriétaire, doit être supprimé séparément.

**Questions :**

**Expliquez chaque comportement observé en vous appuyant sur la notion de boucle de contrôle (Controller Manager).**

Le contrôleur ReplicaSet, qui tourne dans le **kube-controller-manager**, exécute une **boucle de réconciliation**. Il surveille (*watch*) les objets ReplicaSet et Pod via l'API Server et, à chaque événement, compare l'**état souhaité** (`spec.replicas: 3`) à l'**état observé** (le nombre de Pods actifs qui correspondent au sélecteur `app=portal-rs`). Il agit ensuite pour réduire l'écart :

```
          ┌──────────── watch (API Server) ────────────┐
          ▼                                            │
   observé = nb Pods avec app=portal-rs                │
          │                                            │
   observé < 3 ? ──► créer un Pod depuis le template ──┤
   observé > 3 ? ──► supprimer un Pod en trop ─────────┤
   observé = 3 ? ──► rien à faire ─────────────────────┘
```

1. **Pod supprimé** : l'état observé passe à 2 pour 3 souhaités, donc le contrôleur crée un Pod à partir du template (`SuccessfulCreate`). Le Scheduler lui choisit ensuite un nœud et le kubelet le démarre.
2. **Pod isolé avec le même label** : le sélecteur ne regarde que les labels, pas l'origine du Pod. Le ReplicaSet « adopte » donc le Pod `intrus` : il pose une `ownerReference` dessus, ce qui donne 4 Pods pour 3 souhaités. Il en supprime alors un, en priorité le plus récent et le moins avancé, c'est-à-dire l'intrus (`SuccessfulDelete`).
3. **Label retiré** : le Pod ne correspond plus au sélecteur. Le contrôleur le **relâche** (il retire son `ownerReference`), constate qu'il n'a plus que 2 Pods pour 3 souhaités et en crée un nouveau.

**Que devient le Pod dont vous avez retiré le label ? En quoi est-ce utile pour analyser un Pod défaillant sans impacter la production ?**

Il continue de tourner normalement (`Running`, HTTP 200), mais il devient **orphelin** : plus aucun contrôleur ne le gère, il ne sera ni recréé ni supprimé automatiquement. Comme les Services sélectionnent aussi leurs Pods par label, il sort également du load balancing et ne reçoit plus de trafic de production.

C'est une technique de « mise en quarantaine ». Face à un Pod qui se comporte mal (fuite mémoire, réponses lentes, erreurs intermittentes), on retire son label : la production retrouve immédiatement son nombre de replicas sains grâce au remplaçant, et on garde le Pod défaillant intact pour l'analyser à loisir (`kubectl exec`, `logs`, dump mémoire, `tcpdump`…). En comparaison, le supprimer ferait perdre les preuves, et le garder dans le Service continuerait d'impacter les utilisateurs. On le supprime à la main une fois l'analyse terminée.

**Pourquoi ne crée-t-on presque jamais de ReplicaSet directement ?**

Un ReplicaSet ne sait faire qu'une chose : maintenir N copies identiques d'un Pod. Il ne gère pas les **mises à jour** : si on modifie l'image de son template, les Pods existants ne sont pas remplacés, seuls les futurs Pods utiliseront la nouvelle image. Il n'y a ni rolling update, ni historique de révisions, ni rollback.

On utilise donc un **Deployment**, qui crée et pilote lui-même les ReplicaSets : un nouveau ReplicaSet par version, avec une bascule progressive de l'un à l'autre, et l'ancien conservé pour pouvoir revenir en arrière (Partie 4). Le ReplicaSet reste le mécanisme de self-healing sous-jacent, mais on ne le manipule pas directement.

## Partie 4 : Deployments, Rolling Update et Rollback
### Exercice 4.1 – Deployment de l'API

**Manifest `tp2/05-deploy-api.yaml` :**

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  labels:
    app: api
    tier: backend
  annotations:
    kubernetes.io/change-cause: "Deploiement initial traefik/whoami:v1.10"
spec:
  replicas: 4
  selector:
    matchLabels:
      app: api
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  template:
    metadata:
      labels:
        app: api
        tier: backend
    spec:
      containers:
      - name: whoami
        image: traefik/whoami:v1.10
        ports:
        - containerPort: 80
        resources:
          requests:
            cpu: 50m
            memory: 32Mi
          limits:
            cpu: 100m
            memory: 64Mi
        readinessProbe:
          httpGet:
            path: /
            port: 80
          initialDelaySeconds: 2
          periodSeconds: 5
```

Points clés du manifest :

- **requests** : la quantité que le Scheduler **réserve** sur un nœud pour placer le Pod (50 millicœurs, soit 5 % d'un CPU, et 32 Mio).
- **limits** : le plafond appliqué par le noyau via les **cgroups**. Au-delà de 100m, le CPU est bridé (throttling). Au-delà de 64 Mio, le container est tué (`OOMKilled`). Avec des requests inférieures aux limits, le Pod est de classe QoS `Burstable`.
- **readinessProbe** : le kubelet envoie un `GET /` sur le port 80 toutes les 5 s. Tant que la sonde échoue, le Pod n'est pas `Ready` : il est exclu des endpoints des Services, et le rolling update ne passe pas au Pod suivant.
- L'annotation `kubernetes.io/change-cause` alimente la colonne `CHANGE-CAUSE` de `kubectl rollout history`.

**Déploiement et hiérarchie Deployment → ReplicaSet → Pods :**

```powershell
kubectl apply -f tp2/05-deploy-api.yaml
kubectl rollout status deployment/api
kubectl get deploy,rs,pods -l app=api -o wide
```

```
PS> kubectl apply -f tp2/05-deploy-api.yaml
deployment.apps/api created
PS> kubectl rollout status deployment/api
Waiting for deployment "api" rollout to finish: 0 of 4 updated replicas are available...
Waiting for deployment "api" rollout to finish: 1 of 4 updated replicas are available...
Waiting for deployment "api" rollout to finish: 2 of 4 updated replicas are available...
Waiting for deployment "api" rollout to finish: 3 of 4 updated replicas are available...
deployment "api" successfully rolled out

PS> kubectl get deploy,rs,pods -l app=api -o wide
NAME                  READY   UP-TO-DATE   AVAILABLE   AGE   CONTAINERS   IMAGES                 SELECTOR
deployment.apps/api   4/4     4            4           21s   whoami       traefik/whoami:v1.10   app=api

NAME                            DESIRED   CURRENT   READY   AGE   CONTAINERS   IMAGES                 SELECTOR
replicaset.apps/api-f577dbf86   4         4         4       21s   whoami       traefik/whoami:v1.10   app=api,pod-template-hash=f577dbf86

NAME                      READY   STATUS    RESTARTS   AGE   IP            NODE
pod/api-f577dbf86-b6m48   1/1     Running   0          21s   10.244.1.15   tp2-m02
pod/api-f577dbf86-cbkk4   1/1     Running   0          21s   10.244.0.5    tp2
pod/api-f577dbf86-lxkg6   1/1     Running   0          21s   10.244.1.14   tp2-m02
pod/api-f577dbf86-qsnch   1/1     Running   0          21s   10.244.0.6    tp2
```

Extrait de `kubectl describe deployment api` :

```
Annotations:            deployment.kubernetes.io/revision: 1
                        kubernetes.io/change-cause: Deploiement initial traefik/whoami:v1.10
Selector:               app=api
Replicas:               4 desired | 4 updated | 4 total | 4 available | 0 unavailable
StrategyType:           RollingUpdate
RollingUpdateStrategy:  0 max unavailable, 1 max surge
    Limits:
      cpu:     100m
      memory:  64Mi
    Requests:
      cpu:         50m
      memory:      32Mi
    Readiness:     http-get http://:80/ delay=2s timeout=1s period=5s #success=1 #failure=3
Conditions:
  Available      True    MinimumReplicasAvailable
  Progressing    True    NewReplicaSetAvailable
NewReplicaSet:   api-f577dbf86 (4/4 replicas created)
Events:
  Normal  ScalingReplicaSet  91s   deployment-controller  Scaled up replica set api-f577dbf86 from 0 to 4
```

Observations :

- Les noms suivent la hiérarchie `api` (Deployment) → `api-f577dbf86` (ReplicaSet) → `api-f577dbf86-xxxxx` (Pods). `f577dbf86` est le **pod-template-hash**, une empreinte du template de Pod. Il change à chaque modification du template, et c'est ce qui permet au Deployment de distinguer les ReplicaSets de chaque version.
- Les 4 Pods sont `1/1 Ready` : la readinessProbe HTTP répond.
- Le Scheduler a réparti les Pods à 2 par nœud (scoring de répartition), et chaque IP appartient au podCIDR de son nœud (`10.244.0.x` sur `tp2`, `10.244.1.x` sur `tp2-m02`).
- Le sélecteur du ReplicaSet est `app=api,pod-template-hash=f577dbf86` : le Deployment ajoute automatiquement le hash, pour que chaque ReplicaSet ne gère que les Pods de **sa** version.
- L'event `ScalingReplicaSet` vient du `deployment-controller` (dans le Controller Manager). Le Deployment ne crée pas de Pods lui-même : il règle le nombre de replicas de ses ReplicaSets, et c'est le contrôleur ReplicaSet qui crée les Pods.
- `describe` confirme la stratégie (`0 max unavailable, 1 max surge`), les ressources et la sonde. Les paramètres par défaut de la sonde apparaissent aussi : `timeout=1s`, et 3 échecs consécutifs avant de déclarer le Pod non prêt.
- `deployment.kubernetes.io/revision: 1` : c'est la première révision.

**Questions :**

**Que signifient `maxSurge: 1` et `maxUnavailable: 0` concrètement pour 4 replicas ?**

- `maxSurge: 1` : pendant la mise à jour, il peut exister **au plus 4 + 1 = 5 Pods** en même temps.
- `maxUnavailable: 0` : il doit toujours y avoir **au moins 4 Pods `Ready`**. On ne supprime jamais un ancien Pod avant que son remplaçant soit prêt.

La mise à jour se déroule donc **un Pod à la fois** :

```
Ancien RS : 4  4  3  3  2  2  1  1  0
Nouveau RS: 0  1  1  2  2  3  3  4  4
Total     : 4  5  4  5  4  5  4  5  4     (jamais < 4 Ready, jamais > 5)
            ↑ crée 1 nouveau → attend Ready (readinessProbe) → supprime 1 ancien → ...
```

C'est la stratégie la plus prudente : la capacité de service ne baisse jamais. En contrepartie, elle demande un peu de ressources en plus sur le cluster (un Pod supplémentaire) et elle est plus lente.

**Pourquoi est-il dangereux, pour les autres applications du nœud, de ne pas définir de limits ?**

Sans limits, un container peut consommer **toutes** les ressources du nœud. C'est l'effet « voisin bruyant » (*noisy neighbor*) :

- **Mémoire** : une fuite mémoire fait grimper la consommation jusqu'à saturer le nœud. Le kubelet se met alors à **évincer** des Pods (en commençant par les `BestEffort`), ou l'**OOM killer** du noyau tue des processus, qui peuvent appartenir à d'autres applications, voire à des composants système. Une seule application défaillante peut ainsi faire tomber tout le nœud.
- **CPU** : une boucle infinie ou un pic de charge monopolise les cœurs, et les autres Pods voient leur temps de réponse s'effondrer.
- De plus, sans requests, le Scheduler ne sait pas ce que le Pod consomme vraiment : il risque de surcharger un nœud (surréservation).

Les limits (cgroups) cantonnent l'incident au container fautif, qui est bridé ou redémarré seul. En entreprise, on impose souvent des valeurs par défaut au niveau du namespace (objets `LimitRange` et `ResourceQuota`).
### Exercice 4.2 – Rolling update

La mise à jour est faite de manière **déclarative** : dans `tp2/05-deploy-api.yaml`, l'image passe à `traefik/whoami:v1.11` et l'annotation de cause devient `kubernetes.io/change-cause: "Mise a jour vers traefik/whoami:v1.11"`. On réapplique ensuite le fichier.

```powershell
# Terminal 2
kubectl get pods -l app=api -w
# Terminal 1
kubectl apply -f tp2/05-deploy-api.yaml
kubectl rollout status deployment/api
kubectl get rs -l app=api
kubectl rollout history deployment/api
```

Terminal 1 :

```
PS> kubectl apply -f tp2/05-deploy-api.yaml
deployment.apps/api configured
PS> kubectl rollout status deployment/api
Waiting for deployment "api" rollout to finish: 1 out of 4 new replicas have been updated...
Waiting for deployment "api" rollout to finish: 2 out of 4 new replicas have been updated...
Waiting for deployment "api" rollout to finish: 3 out of 4 new replicas have been updated...
Waiting for deployment "api" rollout to finish: 1 old replicas are pending termination...
deployment "api" successfully rolled out
PS> kubectl get rs -l app=api
NAME             DESIRED   CURRENT   READY   AGE
api-5bbc8bd6c5   4         4         4       78s
api-f577dbf86    0         0         0       8m30s
PS> kubectl rollout history deployment/api
deployment.apps/api
REVISION  CHANGE-CAUSE
1         Deploiement initial traefik/whoami:v1.10
2         Mise a jour vers traefik/whoami:v1.11
```

Terminal 2 (surveillance, lignes en double retirées) :

```
PS> kubectl get pods -l app=api -w
NAME                   READY   STATUS              RESTARTS   AGE
api-f577dbf86-b6m48    1/1     Running             0          7m
api-f577dbf86-cbkk4    1/1     Running             0          7m
api-f577dbf86-lxkg6    1/1     Running             0          7m
api-f577dbf86-qsnch    1/1     Running             0          7m
api-5bbc8bd6c5-nt7k9   0/1     Pending             0          0s     ← nouveau n°1 (5 Pods au total)
api-5bbc8bd6c5-nt7k9   0/1     ContainerCreating   0          0s
api-5bbc8bd6c5-nt7k9   0/1     Running             0          3s     ← démarré mais pas encore prêt
api-5bbc8bd6c5-nt7k9   1/1     Running             0          9s     ← readinessProbe OK
api-f577dbf86-lxkg6    1/1     Terminating         0          7m21s  ← alors seulement : suppression ancien n°1
api-5bbc8bd6c5-b2l5j   0/1     Pending             0          0s     ← nouveau n°2
api-f577dbf86-lxkg6    0/1     Error               0          7m21s
api-5bbc8bd6c5-b2l5j   1/1     Running             0          9s
api-f577dbf86-qsnch    1/1     Terminating         0          7m30s  ← ancien n°2
api-5bbc8bd6c5-jvp7g   0/1     Pending             0          0s     ← nouveau n°3
api-5bbc8bd6c5-jvp7g   1/1     Running             0          6s
api-f577dbf86-b6m48    1/1     Terminating         0          7m36s  ← ancien n°3
api-5bbc8bd6c5-2h5sz   0/1     Pending             0          0s     ← nouveau n°4
api-5bbc8bd6c5-2h5sz   1/1     Running             0          6s
api-f577dbf86-cbkk4    1/1     Terminating         0          7m42s  ← ancien n°4
api-f577dbf86-cbkk4    0/1     Error               0          7m42s
```

Observations :

- Un nouveau ReplicaSet `api-5bbc8bd6c5` est apparu : le template a changé (nouvelle image), donc son pod-template-hash aussi.
- On voit le cycle `maxSurge: 1` / `maxUnavailable: 0` se répéter 4 fois : création d'**un** nouveau Pod (5 Pods au total), attente qu'il passe `1/1` (environ 6 à 9 s, soit le délai initial de la sonde plus sa période), puis **seulement** suppression d'un ancien Pod. Le nombre de Pods prêts n'est jamais descendu sous 4.
- Un Pod `Running 0/1` est démarré mais pas encore prêt : sans readinessProbe, Kubernetes l'aurait considéré disponible immédiatement, au risque d'envoyer du trafic à une application pas encore initialisée.
- Les anciens Pods passent `Terminating` puis `Error` : à la suppression, le kubelet envoie `SIGTERM` au container, et `whoami` se termine avec un code de sortie non nul au lieu de s'arrêter proprement. C'est sans conséquence ici (le Pod est déjà retiré des endpoints), mais en production une application doit gérer `SIGTERM` pour terminer ses requêtes en cours (*graceful shutdown*, avec 30 s de grâce par défaut avant `SIGKILL`).
- `rollout history` affiche deux révisions avec leur `CHANGE-CAUSE`, lue dans l'annotation `kubernetes.io/change-cause`, qui est versionnée avec le manifest.

**Questions :**

**Combien de ReplicaSets existent après la mise à jour ? Pourquoi l'ancien est-il conservé ?**

Il en existe **deux** : le nouveau (image v1.11) avec 4 replicas, et l'ancien (v1.10) mis à **0** replica mais **pas supprimé**. Chaque ReplicaSet correspond à une **révision** du Deployment. L'ancien est conservé pour permettre un **rollback instantané** : `kubectl rollout undo` n'a qu'à remonter l'ancien ReplicaSet à 4 et descendre le nouveau à 0, sans rien reconstruire. Le nombre de révisions conservées est fixé par `spec.revisionHistoryLimit` (10 par défaut).

**Décrivez l'ordre dans lequel les Pods ont été créés et supprimés.**

La bascule s'est faite **un Pod à la fois, en commençant toujours par la création** :

1. Création d'un Pod v1.11 (`nt7k9`) : on passe à 5 Pods, la limite autorisée par `maxSurge: 1`.
2. Attente que ce Pod soit `Ready` (readinessProbe réussie, environ 9 s).
3. Suppression d'un Pod v1.10 (`lxkg6`) : on revient à 4 Pods prêts. Immédiatement après, création du Pod v1.11 suivant (`b2l5j`).
4. Même cycle pour `jvp7g` / `qsnch`, puis `2h5sz` / `b6m48`, et enfin suppression du dernier ancien Pod, `cbkk4`.

Comme `maxUnavailable: 0`, aucun ancien Pod n'est supprimé tant que son remplaçant n'est pas prêt. Le service n'a donc jamais fonctionné avec moins de 4 Pods prêts : c'est un déploiement sans interruption.
### Exercice 4.3 – Mise à jour ratée et rollback

On simule ici une mise à jour faite en urgence, en ligne de commande (`kubectl set image`), avec une image qui n'existe pas. Le fichier `tp2/05-deploy-api.yaml` reste en v1.11, ce qui correspond à l'état après le rollback.

```powershell
kubectl annotate deployment api kubernetes.io/change-cause="Mise a jour ratee vers traefik/whoami:v9.99" --overwrite
kubectl set image deployment/api whoami=traefik/whoami:v9.99
kubectl rollout status deployment/api --timeout=60s
kubectl get deploy,rs,pods -l app=api
kubectl describe pod <pod en erreur>
kubectl rollout history deployment/api
kubectl rollout undo deployment/api
kubectl rollout status deployment/api
kubectl rollout history deployment/api
```

**État pendant la mise à jour ratée :**

```
PS> kubectl get deploy,rs,pods -l app=api
NAME                  READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/api   4/4     1            4           124m

NAME                             DESIRED   CURRENT   READY   AGE
replicaset.apps/api-5bbc8bd6c5   4         4         4       117m
replicaset.apps/api-6d97ddb659   1         1         0       90s
replicaset.apps/api-f577dbf86    0         0         0       124m

NAME                       READY   STATUS             RESTARTS   AGE
pod/api-5bbc8bd6c5-2h5sz   1/1     Running            0          117m
pod/api-5bbc8bd6c5-b2l5j   1/1     Running            0          117m
pod/api-5bbc8bd6c5-jvp7g   1/1     Running            0          117m
pod/api-5bbc8bd6c5-nt7k9   1/1     Running            0          117m
pod/api-6d97ddb659-6jj7l   0/1     ImagePullBackOff   0          90s
```

Observations :

- Un troisième ReplicaSet `api-6d97ddb659` (v9.99) a été créé avec **1** replica (`maxSurge: 1`), mais son Pod n'est jamais prêt (`READY 0`).
- Le Deployment affiche `READY 4/4` et `AVAILABLE 4` : les 4 Pods v1.11 sont **toujours en service**. `UP-TO-DATE 1` indique qu'un seul Pod utilise le nouveau template.
- Le Pod `api-6d97ddb659-6jj7l` est en `ImagePullBackOff` : le kubelet n'arrive pas à télécharger l'image et réessaie avec un délai croissant.
- Le rolling update est bloqué : comme `maxUnavailable: 0`, aucun Pod v1.11 ne sera supprimé tant que le nouveau n'est pas prêt.

**Identification de l'erreur :**

```
PS> kubectl rollout status deployment/api --timeout=60s
Waiting for deployment "api" rollout to finish: 1 out of 4 new replicas have been updated...
error: timed out waiting for the condition

PS> kubectl describe pod api-6d97ddb659-6jj7l
Node:             tp2-m02/192.168.58.3
Status:           Pending
Controlled By:  ReplicaSet/api-6d97ddb659
Containers:
  whoami:
    Container ID:
    Image:          traefik/whoami:v9.99
    State:          Waiting
      Reason:       ImagePullBackOff
    Ready:          False
Events:
  Type     Reason     Age                  From               Message
  Normal   Scheduled  3m32s                default-scheduler  Successfully assigned tp2/api-6d97ddb659-6jj7l to tp2-m02
  Normal   Pulling    37s (x5 over 3m31s)  kubelet            Pulling image "traefik/whoami:v9.99"
  Warning  Failed     36s (x5 over 3m31s)  kubelet            Failed to pull image "traefik/whoami:v9.99": rpc error: code = NotFound desc = failed to pull and unpack image "docker.io/traefik/whoami:v9.99": failed to resolve reference "docker.io/traefik/whoami:v9.99": docker.io/traefik/whoami:v9.99: not found
  Warning  Failed     36s (x5 over 3m31s)  kubelet            Error: ErrImagePull
  Normal   BackOff    7s (x12 over 3m31s)  kubelet            Back-off pulling image "traefik/whoami:v9.99"
  Warning  Failed     7s (x12 over 3m31s)  kubelet            Error: ImagePullBackOff
```

Le diagnostic se lit dans les events : le kubelet de `tp2-m02` demande l'image à containerd (via le CRI), et le registre Docker Hub répond `not found` : le tag `v9.99` n'existe pas. Le kubelet alterne alors `ErrImagePull` (échec d'une tentative) et `ImagePullBackOff` (attente croissante avant la prochaine tentative). Le container n'a jamais été créé (pas de `Container ID`).

**1. L'application est-elle toujours disponible ?** Oui. Le Deployment affiche toujours `AVAILABLE 4`, et les 4 Pods v1.11 sont restés `1/1 Running`. Avec `maxUnavailable: 0`, le contrôleur n'a pas le droit de supprimer un ancien Pod tant que le nouveau n'est pas prêt, et il ne le sera jamais. Le rolling update reste donc bloqué sans aucun impact sur le service.

**Historique et rollback :**

```
PS> kubectl rollout history deployment/api
REVISION  CHANGE-CAUSE
1         Deploiement initial traefik/whoami:v1.10
2         Mise a jour ratee vers traefik/whoami:v9.99
3         Mise a jour ratee vers traefik/whoami:v9.99

PS> kubectl rollout undo deployment/api
Warning: resource deployments/api was previously managed with 'kubectl apply'. Rolling back will not update the kubectl.kubernetes.io/last-applied-configuration annotation, which may cause unexpected behavior on future 'kubectl apply' operations. Consider using 'kubectl apply' with your previous configuration file instead.
deployment.apps/api rolled back
PS> kubectl rollout status deployment/api
deployment "api" successfully rolled out
PS> kubectl rollout history deployment/api
REVISION  CHANGE-CAUSE
1         Deploiement initial traefik/whoami:v1.10
3         Mise a jour ratee vers traefik/whoami:v9.99
4         Mise a jour ratee vers traefik/whoami:v9.99
PS> kubectl get rs -l app=api
NAME             DESIRED   CURRENT   READY   AGE
api-5bbc8bd6c5   4         4         4       120m
api-6d97ddb659   0         0         0       3m59s
api-f577dbf86    0         0         0       127m
```

Observations :

- Le rollback est **instantané** : le ReplicaSet v1.11 (`api-5bbc8bd6c5`) avait toujours ses 4 Pods. Le Deployment a simplement remis le ReplicaSet v9.99 à 0, ce qui a supprimé le Pod en échec.
- La révision 2 **disparaît** et réapparaît sous le numéro **4** : un rollback ne « revient » pas en arrière dans la numérotation, il **republie** l'ancien template comme nouvelle révision. Chaque révision correspond à un ReplicaSet (son annotation `deployment.kubernetes.io/revision` passe de 2 à 4).
- **Piège sur `CHANGE-CAUSE`** : la cause affichée pour chaque révision est stockée sur le **ReplicaSet**, recopiée depuis l'annotation du Deployment. L'annotation ayant été posée **avant** `set image`, elle a été recopiée sur le ReplicaSet alors actif (la révision 2, v1.11) : les révisions 2, puis 4, affichent donc à tort « ratee ». Il faut annoter **après** le changement, ou mieux, inclure l'annotation dans le manifest, comme pour les révisions 1 et 2.
- **Avertissement `last-applied-configuration`** : le Deployment était géré par `kubectl apply`, mais `set image` et `rollout undo` l'ont modifié sans mettre à jour cette annotation. Un futur `apply` comparerait le fichier à une base obsolète. On résout ce décalage en réappliquant le manifest (`tp2/05-deploy-api.yaml`, déjà en v1.11) : le template étant identique, aucun Pod n'est recréé, mais l'annotation et le `change-cause` sont resynchronisés. C'est l'illustration du principe : en production, **le fichier Git reste la source de vérité**, et un rollback se fait de préférence par `git revert` puis `kubectl apply`.

**Resynchronisation avec le manifest :**

```
PS> kubectl apply -f tp2/05-deploy-api.yaml
deployment.apps/api unchanged
PS> kubectl rollout history deployment/api
REVISION  CHANGE-CAUSE
1         Deploiement initial traefik/whoami:v1.10
3         Mise a jour ratee vers traefik/whoami:v9.99
4         Mise a jour vers traefik/whoami:v1.11
```

Le cluster correspond de nouveau au fichier versionné (`unchanged` : aucune modification à appliquer, aucun Pod recréé). L'historique est maintenant cohérent : la révision 4, l'état actuel en v1.11, porte la bonne cause, et la révision 3 garde la trace de la mise à jour ratée.

**Questions :**

**Pourquoi `maxUnavailable: 0` a-t-il protégé la production ici ?**

Avec `maxUnavailable: 0`, le Deployment n'a le droit de supprimer un ancien Pod que lorsqu'un nouveau est **prêt**. Le premier Pod v9.99 ne démarre jamais : l'image est introuvable (`ErrImagePull`, puis `ImagePullBackOff`), donc il ne devient jamais `Ready`. Le rolling update reste bloqué à la toute première étape : 1 Pod en échec (autorisé par `maxSurge: 1`) et les **4 Pods v1.11 toujours en service**. Les utilisateurs ne voient aucune coupure. Le seul effet visible est un déploiement qui « n'avance pas », et la condition `Progressing` finit par passer à `False` (`ProgressDeadlineExceeded`, après 600 s par défaut).

**Quelle aurait été la conséquence avec la stratégie `Recreate` ? Dans quel cas réel `Recreate` reste-t-elle pertinente ?**

`Recreate` supprime **tous** les anciens Pods **avant** de créer les nouveaux. Avec une image inexistante, on aurait eu 4 anciens Pods supprimés, puis 4 nouveaux bloqués en `ImagePullBackOff` : une **panne totale** de l'API, jusqu'au rollback manuel.

`Recreate` reste pertinente quand deux versions **ne doivent pas tourner en même temps** :

- une application qui détient un verrou exclusif ou un volume `ReadWriteOnce` (par exemple une base de données mono-instance, ou une application qui écrit sur un disque qui ne peut être monté que par un seul Pod) ;
- une migration de schéma de base de données incompatible entre l'ancienne et la nouvelle version ;
- un logiciel sous licence limitée en nombre d'instances, ou un environnement de développement où une courte coupure est acceptable.
### Exercice 4.4 – Recreate vs RollingUpdate

**Manifest `tp2/06-deploy-api-recreate.yaml`** : c'est une copie du Deployment `api`, avec trois différences.

- Le nom et les labels deviennent `api-recreate`. C'est indispensable : si le Deployment gardait le label `app: api`, son sélecteur chevaucherait celui de `api`, et le futur Service `api` enverrait du trafic vers les deux.
- `strategy.type: Recreate`, sans bloc `rollingUpdate`.
- L'annotation de cause est adaptée.

```yaml
spec:
  replicas: 4
  selector:
    matchLabels:
      app: api-recreate
  strategy:
    type: Recreate
  template:
    metadata:
      labels:
        app: api-recreate
        tier: backend
    spec:
      containers:
      - name: whoami
        image: traefik/whoami:v1.10
        # (ressources et readinessProbe identiques au Deployment api)
```

```powershell
# Terminal 2
kubectl get pods -l app=api-recreate -w
# Terminal 1
kubectl apply -f tp2/06-deploy-api-recreate.yaml
kubectl rollout status deployment/api-recreate
kubectl set image deployment/api-recreate whoami=traefik/whoami:v1.11
kubectl rollout status deployment/api-recreate
kubectl describe deployment api-recreate
```

```
PS> kubectl apply -f tp2/06-deploy-api-recreate.yaml
deployment.apps/api-recreate created
PS> kubectl rollout status deployment/api-recreate
Waiting for deployment "api-recreate" rollout to finish: 0 of 4 updated replicas are available...
Waiting for deployment "api-recreate" rollout to finish: 3 of 4 updated replicas are available...
deployment "api-recreate" successfully rolled out
PS> kubectl set image deployment/api-recreate whoami=traefik/whoami:v1.11
PS> kubectl rollout status deployment/api-recreate
deployment "api-recreate" successfully rolled out
PS> kubectl describe deployment api-recreate
Annotations:        deployment.kubernetes.io/revision: 2
Replicas:           4 desired | 4 updated | 4 total | 4 available | 0 unavailable
StrategyType:       Recreate
    Image:      traefik/whoami:v1.11
OldReplicaSets:  api-recreate-64d65688cb (0/0 replicas created)
NewReplicaSet:   api-recreate-6465678b7c (4/4 replicas created)
Events:
  Type    Reason             Age    From                   Message
  Normal  ScalingReplicaSet  4m47s  deployment-controller  Scaled up replica set api-recreate-64d65688cb from 0 to 4
  Normal  ScalingReplicaSet  39s    deployment-controller  Scaled down replica set api-recreate-64d65688cb from 4 to 0
  Normal  ScalingReplicaSet  38s    deployment-controller  Scaled up replica set api-recreate-6465678b7c from 0 to 4
```

Observations :

- Les events montrent la différence fondamentale avec le RollingUpdate. Avec `Recreate`, le contrôleur fait **deux opérations massives** : l'ancien ReplicaSet passe de **4 à 0**, puis, une seconde plus tard, le nouveau passe de **0 à 4**.
- En 4.2, au contraire, les events du Deployment `api` alternaient des pas de 1 (5 → 4 → 5…), avec un ancien ReplicaSet descendu progressivement.
- Entre les deux opérations, **aucun Pod n'était en service** : le temps d'arrêt dure de la suppression des anciens Pods jusqu'au passage `Ready` des nouveaux (environ 6 à 9 s ici, avec le téléchargement de l'image et la readinessProbe).
- L'ancien ReplicaSet est conservé à 0 replica, comme avec RollingUpdate : le rollback reste possible, mais il provoquerait lui aussi une interruption.

**Comparaison avec l'exercice 4.2 :**

| | RollingUpdate (`maxSurge: 1`, `maxUnavailable: 0`) | Recreate |
|---|---|---|
| Ordre | Créer 1 nouveau → attendre Ready → supprimer 1 ancien, ×4 | Supprimer les 4 anciens → attendre leur disparition → créer les 4 nouveaux |
| Pods prêts pendant la mise à jour | Toujours ≥ 4 | **0** pendant quelques secondes |
| Interruption de service | Aucune | Oui (de l'arrêt des anciens jusqu'au Ready des nouveaux) |
| Cohabitation de deux versions | Oui, temporairement | Jamais |
| Ressources supplémentaires | +1 Pod (surge) | Aucune |
| En cas d'image cassée | Bloqué, production intacte (4.3) | Panne totale |

## Partie 5 : Services et réseau
### Exercice 5.1 – Service ClusterIP et load balancing

**Manifest `tp2/07-svc-api.yaml` :**

```yaml
apiVersion: v1
kind: Service
metadata:
  name: api
  labels:
    app: api
    tier: backend
spec:
  type: ClusterIP
  selector:
    app: api
  ports:
  - name: http
    protocol: TCP
    port: 80
    targetPort: 80
```

- `selector` : le Service cible **tous les Pods `Ready`** qui portent le label `app: api`. Le contrôleur EndpointSlice (dans le Controller Manager) tient à jour la liste de leurs IP.
- `port` : le port exposé sur l'IP virtuelle du Service (ClusterIP). `targetPort` : le port du container vers lequel le trafic est redirigé.

**Création du Service et comparaison endpoints / IP des Pods :**

```
PS> kubectl apply -f tp2/07-svc-api.yaml
service/api created

PS> kubectl get svc api -o wide
NAME   TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)   AGE   SELECTOR
api    ClusterIP   10.106.99.55   <none>        80/TCP    0s    app=api

PS> kubectl describe svc api
Selector:                 app=api
Type:                     ClusterIP
IP:                       10.106.99.55
Port:                     http  80/TCP
TargetPort:               80/TCP
Endpoints:                10.244.0.7:80,10.244.1.17:80,10.244.1.16:80 + 1 more...
Session Affinity:         None
Internal Traffic Policy:  Cluster

PS> kubectl get endpointslices -l kubernetes.io/service-name=api
NAME        ADDRESSTYPE   PORTS   ENDPOINTS                                        AGE
api-xx8gg   IPv4          80      10.244.0.7,10.244.1.17,10.244.1.16 + 1 more...   0s

PS> kubectl get pods -l app=api -o wide
NAME                   READY   STATUS    RESTARTS   AGE    IP            NODE
api-5bbc8bd6c5-2h5sz   1/1     Running   0          137m   10.244.0.8    tp2
api-5bbc8bd6c5-b2l5j   1/1     Running   0          137m   10.244.0.7    tp2
api-5bbc8bd6c5-jvp7g   1/1     Running   0          137m   10.244.1.17   tp2-m02
api-5bbc8bd6c5-nt7k9   1/1     Running   0          137m   10.244.1.16   tp2-m02
```

Les endpoints du Service sont exactement les IP des 4 Pods `app=api` (port 80). La ClusterIP `10.106.99.55` appartient à la plage des Services (`--service-cluster-ip-range=10.96.0.0/12` de l'API Server), distincte du réseau des Pods.

**Pod de test et 10 appels au Service par son nom :**

```
PS> kubectl run test --image=busybox:1.36 --restart=Never -- sleep 36000
pod/test created
PS> kubectl exec test -- sh -c "for i in 1 2 3 4 5 6 7 8 9 10; do wget -qO- api | grep -E 'Hostname|IP: 10'; done"
Hostname: api-5bbc8bd6c5-nt7k9
IP: 10.244.1.16
Hostname: api-5bbc8bd6c5-jvp7g
IP: 10.244.1.17
Hostname: api-5bbc8bd6c5-2h5sz
IP: 10.244.0.8
Hostname: api-5bbc8bd6c5-nt7k9
IP: 10.244.1.16
Hostname: api-5bbc8bd6c5-2h5sz
IP: 10.244.0.8
Hostname: api-5bbc8bd6c5-nt7k9
IP: 10.244.1.16
Hostname: api-5bbc8bd6c5-jvp7g
IP: 10.244.1.17
Hostname: api-5bbc8bd6c5-jvp7g
IP: 10.244.1.17
Hostname: api-5bbc8bd6c5-2h5sz
IP: 10.244.0.8
Hostname: api-5bbc8bd6c5-2h5sz
IP: 10.244.0.8
```

Observations :

- Les réponses viennent de Pods différents, sur les deux nœuds : le trafic est réparti.
- La répartition est **aléatoire** (pas un tourniquet strict) : sur 10 appels, un Pod a répondu 4 fois et `b2l5j` aucune fois. C'est le comportement du mode iptables, qui tire au sort chaque nouvelle connexion (voir 5.3).
- Lors d'un premier essai, lancé quelques secondes après la création du Service, le tout premier appel a renvoyé `Connection refused` : les endpoints n'avaient pas encore été propagés à kube-proxy, et un Service sans endpoint est programmé avec une règle `REJECT` (constaté en 5.4).

**Scaling à 6 replicas :**

```
PS> kubectl scale deployment api --replicas=6
deployment.apps/api scaled
PS> kubectl rollout status deployment/api
deployment "api" successfully rolled out
PS> kubectl get endpointslices -l kubernetes.io/service-name=api -o jsonpath="{range .items[*].endpoints[*]}{.addresses[0]}{'\t'}{.nodeName}{'\t'}{.targetRef.name}{'\n'}{end}"
10.244.0.7	tp2	api-5bbc8bd6c5-b2l5j
10.244.1.17	tp2-m02	api-5bbc8bd6c5-jvp7g
10.244.1.16	tp2-m02	api-5bbc8bd6c5-nt7k9
10.244.0.8	tp2	api-5bbc8bd6c5-2h5sz
10.244.1.24	tp2-m02	api-5bbc8bd6c5-7gzkt
10.244.0.13	tp2	api-5bbc8bd6c5-w8g7b
PS> kubectl get svc api
NAME   TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)   AGE
api    ClusterIP   10.106.99.55   <none>        80/TCP    36s
```

Les deux nouveaux Pods (`7gzkt`, `w8g7b`) ont été ajoutés **automatiquement** à l'EndpointSlice dès qu'ils sont devenus `Ready`, sans toucher au Service. La ClusterIP n'a pas bougé (`10.106.99.55`).

**Questions :**

**Le load balancing est-il effectif ? Quel composant le met en place sur chaque nœud ?**

Oui : sur 10 appels au nom `api`, les réponses proviennent de plusieurs Pods différents (champs `Hostname` et `IP` variables). C'est **kube-proxy**, présent sur chaque nœud via un DaemonSet, qui le met en place. Il surveille les Services et les EndpointSlices via l'API Server et les traduit en règles **iptables** (table `nat`) dans le noyau du nœud. La répartition est faite par le noyau lui-même, au moment où le paquet sort du Pod client : chaque nouvelle connexion est envoyée aléatoirement vers l'un des Pods. Il n'y a ni proxy en écoute ni saut réseau supplémentaire. C'est un DNAT distribué, présent sur tous les nœuds.

**Pourquoi l'IP du Service ne change-t-elle pas alors que celles des Pods changent ?**

La ClusterIP est une **IP virtuelle stable**, attribuée une seule fois à la création du Service (dans la plage des Services, `10.96.0.0/12` par défaut sur Minikube) et stockée dans etcd. Elle ne dépend d'aucun Pod. Les Pods, eux, sont éphémères : à chaque recréation (rolling update, self-healing, scaling), ils obtiennent une nouvelle IP dans le podCIDR de leur nœud. Le Service sert de couche d'indirection : les clients visent toujours la même IP (ou le même nom DNS), et seule la liste des endpoints derrière est mise à jour automatiquement. C'est le même principe qu'une VIP de répartiteur de charge (HAProxy, F5) devant un pool de serveurs.

### Exercice 5.2 – Résolution DNS dans le cluster

```
PS> kubectl exec test -- cat /etc/resolv.conf
search tp2.svc.cluster.local svc.cluster.local cluster.local
nameserver 10.96.0.10
options ndots:5

PS> kubectl exec test -- nslookup api
Server:		10.96.0.10
Address:	10.96.0.10:53

** server can't find api.cluster.local: NXDOMAIN
** server can't find api.svc.cluster.local: NXDOMAIN

Name:	api.tp2.svc.cluster.local
Address: 10.106.99.55

PS> kubectl exec test -- nslookup api.tp2.svc.cluster.local
Server:		10.96.0.10
Address:	10.96.0.10:53

Name:	api.tp2.svc.cluster.local
Address: 10.106.99.55

PS> kubectl get svc -n kube-system -o wide
NAME       TYPE        CLUSTER-IP   EXTERNAL-IP   PORT(S)                  AGE     SELECTOR
kube-dns   ClusterIP   10.96.0.10   <none>        53/UDP,53/TCP,9153/TCP   4h39m   k8s-app=kube-dns

PS> kubectl get endpointslices -n kube-system -l kubernetes.io/service-name=kube-dns
NAME             ADDRESSTYPE   PORTS        ENDPOINTS    AGE
kube-dns-rs9zx   IPv4          53,53,9153   10.244.0.2   4h39m

PS> kubectl get pods -n kube-system -l k8s-app=kube-dns -o wide
NAME                       READY   STATUS    RESTARTS   AGE     IP           NODE
coredns-559f6c778d-49mkg   1/1     Running   0          4h39m   10.244.0.2   tp2
```

Observations :

- Le kubelet a écrit le `/etc/resolv.conf` du Pod (politique `dnsPolicy: ClusterFirst`). Le serveur DNS `10.96.0.10` est la **ClusterIP du Service `kube-dns`** du namespace `kube-system`, derrière lequel se trouve le Pod **CoreDNS** (`10.244.0.2`, vu en 0.1). Le DNS du cluster est donc lui-même un Service, joint via les mêmes règles iptables que `api`.
- Le nom court `api` est résolu en `api.tp2.svc.cluster.local` → `10.106.99.55`, la ClusterIP du Service.
- Les lignes `NXDOMAIN` viennent du `nslookup` de busybox, qui interroge en parallèle **toutes** les combinaisons de la liste `search` (`api.svc.cluster.local`, `api.cluster.local`…). Seule `api.tp2.svc.cluster.local` existe. Le FQDN complet donne une réponse directe, sans essais inutiles.

**Questions :**

**Quel est le FQDN complet du Service `api` ?**

`api.tp2.svc.cluster.local`, de la forme `<service>.<namespace>.svc.<domaine du cluster>`. Le domaine par défaut est `cluster.local`.

**À quoi servent les domaines de recherche configurés dans le Pod ? Pourquoi le nom court `api` suffit-il ?**

La ligne `search tp2.svc.cluster.local svc.cluster.local cluster.local` indique au résolveur les suffixes à ajouter à un nom incomplet. Avec `options ndots:5`, tout nom contenant moins de 5 points est considéré comme relatif : le résolveur essaie d'abord `api.tp2.svc.cluster.local`, puis `api.svc.cluster.local`, et ainsi de suite. Le premier suffixe correspond au **namespace du Pod** (`tp2`) : le nom court `api` désigne donc naturellement le Service `api` **du même namespace**. C'est ce qui permet d'écrire `http://api` dans la configuration d'une application, quel que soit l'environnement où elle est déployée. C'est le même mécanisme que la directive `search` d'un `resolv.conf` classique sur un serveur Linux d'entreprise (`search corp.local`).

**Que se passe-t-il pour la résolution si le Pod DNS du cluster tombe ?**

CoreDNS ne tourne ici qu'en **un seul** exemplaire (Minikube le réduit à 1 replica). S'il tombe, le Service `kube-dns` n'a plus d'endpoint : toutes les requêtes DNS des Pods échouent (délai dépassé ou refus), donc **plus aucune résolution de nom** de Service ni de nom externe. Les connexions déjà établies et les accès **par IP** continuent de fonctionner, car le data plane (iptables) ne dépend pas du DNS. En pratique, presque toutes les applications utilisant des noms, c'est une panne quasi générale. Le Deployment CoreDNS recréera le Pod (self-healing), mais il y aura une coupure. En production, on fait tourner **au moins 2 replicas** de CoreDNS sur des nœuds différents, souvent avec un cache local sur chaque nœud (NodeLocal DNSCache).

### Exercice 5.3 – Sous le capot : kube-proxy et iptables

**1. Ping de l'IP du Service, puis de l'IP d'un Pod (depuis le Pod `test`, sur `tp2-m02`) :**

```
PS> kubectl exec test -- ping -c 3 -W 2 10.106.99.55
PING 10.106.99.55 (10.106.99.55): 56 data bytes
--- 10.106.99.55 ping statistics ---
3 packets transmitted, 0 packets received, 100% packet loss
command terminated with exit code 1

PS> kubectl exec test -- ping -c 3 10.244.1.16
PING 10.244.1.16 (10.244.1.16): 56 data bytes
64 bytes from 10.244.1.16: seq=0 ttl=63 time=0.222 ms
64 bytes from 10.244.1.16: seq=1 ttl=63 time=0.063 ms
64 bytes from 10.244.1.16: seq=2 ttl=63 time=0.095 ms
--- 10.244.1.16 ping statistics ---
3 packets transmitted, 3 packets received, 0% packet loss

PS> kubectl exec test -- wget -qO- -T 3 http://10.106.99.55
Hostname: api-5bbc8bd6c5-2h5sz
```

L'IP du Service n'est portée par **aucune interface** : la recherche sur le nœud ne la trouve pas.

```
PS> minikube -p tp2 ssh -- "ip -4 addr show | grep -c 10.106.99.55"
0
```

**2. Règles NAT créées par kube-proxy pour le Service `api` (6 replicas) :**

```
PS> minikube -p tp2 ssh -- sudo iptables -t nat -L KUBE-SERVICES -n | Select-String "api"
KUBE-SVC-XVCXRODAJAKHKXBU  6  --  0.0.0.0/0   10.106.99.55   /* tp2/api:http cluster IP */ tcp dpt:80

PS> minikube -p tp2 ssh -- sudo iptables -t nat -L KUBE-SVC-XVCXRODAJAKHKXBU -n
Chain KUBE-SVC-XVCXRODAJAKHKXBU (1 references)
target                     prot opt source           destination
KUBE-MARK-MASQ             6    -- !10.244.0.0/16    10.106.99.55  /* tp2/api:http cluster IP */ tcp dpt:80
KUBE-SEP-4OPIMV64ANVQPRSR  0    --  0.0.0.0/0        0.0.0.0/0     /* tp2/api:http -> 10.244.0.13:80 */ statistic mode random probability 0.16666666651
KUBE-SEP-I6Y2M2CSHRJGPQ43  0    --  0.0.0.0/0        0.0.0.0/0     /* tp2/api:http -> 10.244.0.7:80 */  statistic mode random probability 0.20000000019
KUBE-SEP-ALMBF3TGR3BWXTIC  0    --  0.0.0.0/0        0.0.0.0/0     /* tp2/api:http -> 10.244.0.8:80 */  statistic mode random probability 0.25000000000
KUBE-SEP-4BWB7DJKHY7WKSBK  0    --  0.0.0.0/0        0.0.0.0/0     /* tp2/api:http -> 10.244.1.16:80 */ statistic mode random probability 0.33333333349
KUBE-SEP-YQOYAMFXHVROYZ5L  0    --  0.0.0.0/0        0.0.0.0/0     /* tp2/api:http -> 10.244.1.17:80 */ statistic mode random probability 0.50000000000
KUBE-SEP-OSEKCF7F65OGSEQO  0    --  0.0.0.0/0        0.0.0.0/0     /* tp2/api:http -> 10.244.1.24:80 */

PS> minikube -p tp2 ssh -- sudo iptables -t nat -L KUBE-SEP-4OPIMV64ANVQPRSR -n
Chain KUBE-SEP-4OPIMV64ANVQPRSR (1 references)
target          prot opt source         destination
KUBE-MARK-MASQ  0    --  10.244.0.13    0.0.0.0/0    /* tp2/api:http */
DNAT            6    --  0.0.0.0/0      0.0.0.0/0    /* tp2/api:http */ tcp to:10.244.0.13:80
```

**3. Chaînes et probabilités :**

```
PREROUTING / OUTPUT (table nat)
   └─► KUBE-SERVICES          : -d 10.106.99.55 --dport 80  → KUBE-SVC-XVCX...   (1 règle par Service)
          └─► KUBE-SVC-XVCX...  : tirage au sort parmi les endpoints            (1 chaîne par Service)
                 ├─ p=1/6 ─► KUBE-SEP-4OPI... → DNAT 10.244.0.13:80            (1 chaîne par endpoint)
                 ├─ p=1/5 ─► KUBE-SEP-I6Y2... → DNAT 10.244.0.7:80
                 ├─ p=1/4 ─► KUBE-SEP-ALMB... → DNAT 10.244.0.8:80
                 ├─ p=1/3 ─► KUBE-SEP-4BWB... → DNAT 10.244.1.16:80
                 ├─ p=1/2 ─► KUBE-SEP-YQOY... → DNAT 10.244.1.17:80
                 └─ (reste) ► KUBE-SEP-OSEK... → DNAT 10.244.1.24:80
   KUBE-MARK-MASQ : pose la marque 0x4000 → KUBE-POSTROUTING fera un MASQUERADE (SNAT)
```

**Après réduction à 2 replicas :**

```
PS> kubectl scale deployment api --replicas=2
PS> minikube -p tp2 ssh -- sudo iptables -t nat -L KUBE-SVC-XVCXRODAJAKHKXBU -n
Chain KUBE-SVC-XVCXRODAJAKHKXBU (1 references)
target                     prot opt source           destination
KUBE-MARK-MASQ             6    -- !10.244.0.0/16    10.106.99.55  /* tp2/api:http cluster IP */ tcp dpt:80
KUBE-SEP-I6Y2M2CSHRJGPQ43  0    --  0.0.0.0/0        0.0.0.0/0     /* tp2/api:http -> 10.244.0.7:80 */ statistic mode random probability 0.50000000000
KUBE-SEP-ALMBF3TGR3BWXTIC  0    --  0.0.0.0/0        0.0.0.0/0     /* tp2/api:http -> 10.244.0.8:80 */
PS> kubectl scale deployment api --replicas=4      # retour à l'état du manifest
```

**Questions :**

**Pourquoi le ping vers l'IP du Service échoue-t-il alors que l'appel HTTP fonctionne ? L'IP du Service est-elle portée par une interface ?**

La ClusterIP est **virtuelle** : aucune interface ne la porte, ni sur les nœuds ni dans les Pods (`grep -c` renvoie 0), et aucune machine ne répond aux requêtes ARP pour elle. Elle n'existe que sous forme de **règles iptables** écrites par kube-proxy, et ces règles ne correspondent qu'au couple **protocole + port** déclaré dans le Service (`-p tcp --dport 80`).

- L'appel HTTP (TCP/80) correspond à la règle : le paquet est translaté (DNAT) vers l'IP d'un vrai Pod avant le routage, donc il arrive à destination.
- Le ping utilise **ICMP**, qui n'a pas de port : aucune règle ne le capture, le paquet part vers `10.106.99.55` tel quel, personne ne répond, et on obtient 100 % de perte.

Le ping direct vers un Pod fonctionne, car l'IP du Pod est réelle, portée par son `eth0`. Le `ttl=63` (64 − 1) montre qu'il y a un saut de routage par le nœud (veth → table de routage du nœud → veth du Pod cible).

**Comment iptables répartit-il le trafic entre les Pods ? Que deviennent ces règles si vous scalez à 2 replicas ?**

La chaîne `KUBE-SVC-…` contient une règle par endpoint, évaluées **dans l'ordre**, avec le module `statistic --mode random`. Pour N endpoints, la règle i a une probabilité `1/(N−i+1)` : 1/6, 1/5, 1/4, 1/3, 1/2, puis la dernière sans condition. Ces probabilités sont **conditionnelles** : la deuxième règle n'est évaluée que si la première n'a pas été choisie. Au final, chaque Pod a exactement la même chance : 1/6 × 1 = 5/6 × 1/5 = 4/6 × 1/4 = … = **1/6**. Le tirage a lieu au **premier paquet** de la connexion (état `NEW`). Le module conntrack mémorise ensuite la translation, et tous les paquets suivants de la même connexion vont au même Pod.

À 2 replicas, kube-proxy, qui surveille les EndpointSlices, **réécrit** la chaîne : il ne reste que deux chaînes `KUBE-SEP`, avec une probabilité de 0,5 pour la première, et la seconde en dernier recours. Les règles suivent donc dynamiquement l'état des endpoints, dans les deux sens.

**Quel type de NAT est appliqué pour atteindre un Pod ?**

Un **DNAT** (*Destination NAT*) : l'adresse de destination `10.106.99.55:80` (le Service) est remplacée par `IP_du_Pod:80` (règle `DNAT --to-destination` de la chaîne `KUBE-SEP`). Le retour est « dé-NATé » automatiquement grâce à conntrack, et le client voit la réponse venir de la ClusterIP.

Dans certains cas, kube-proxy ajoute aussi un **SNAT** (`MASQUERADE`) : les paquets marqués par `KUBE-MARK-MASQ` (marque `0x4000`), c'est-à-dire le trafic provenant de l'extérieur du réseau des Pods (`! -s 10.244.0.0/16`), ou un Pod qui se joint lui-même via le Service (*hairpin*). Le SNAT garantit que la réponse revient par le même nœud, pour être correctement « dé-NATée ».

### Exercice 5.4 – Casser le sélecteur

Le sélecteur de `tp2/07-svc-api.yaml` est modifié en `app: apii`, puis le fichier est réappliqué.

```
PS> kubectl apply -f tp2/07-svc-api.yaml
service/api configured

PS> kubectl get svc api -o wide
NAME   TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)   AGE    SELECTOR
api    ClusterIP   10.106.99.55   <none>        80/TCP    100s   app=apii

PS> kubectl describe svc api | Select-String "Selector|Endpoints"
Selector:                 app=apii
Endpoints:

PS> kubectl get endpointslices -l kubernetes.io/service-name=api
NAME        ADDRESSTYPE   PORTS     ENDPOINTS   AGE
api-xx8gg   IPv4          <unset>   <unset>     101s

PS> minikube -p tp2 ssh -- sudo iptables-save | Select-String "tp2/api"
-A KUBE-SERVICES -d 10.106.99.55/32 -p tcp -m comment --comment "tp2/api:http has no endpoints" -m tcp --dport 80 -j REJECT --reject-with icmp-port-unreachable

PS> kubectl exec test -- wget -qO- -T 3 api
wget: can't connect to remote host (10.106.99.55): Connection refused
command terminated with exit code 1

PS> kubectl get pods -l app=api --show-labels
NAME                   READY   STATUS    RESTARTS   AGE    LABELS
api-5bbc8bd6c5-2h5sz   1/1     Running   0          139m   app=api,pod-template-hash=5bbc8bd6c5,tier=backend
api-5bbc8bd6c5-6tc5g   1/1     Running   0          23s    app=api,pod-template-hash=5bbc8bd6c5,tier=backend
api-5bbc8bd6c5-b2l5j   1/1     Running   0          139m   app=api,pod-template-hash=5bbc8bd6c5,tier=backend
api-5bbc8bd6c5-n7bjg   1/1     Running   0          23s    app=api,pod-template-hash=5bbc8bd6c5,tier=backend
```

Observations :

- Les Pods fonctionnent parfaitement (`1/1 Running`), mais aucun ne porte le label `app=apii` : l'EndpointSlice est **vide**.
- Le DNS résout toujours `api` vers la ClusterIP, puisque le Service existe. Mais kube-proxy a remplacé toutes les chaînes `KUBE-SVC` / `KUBE-SEP` par **une seule règle `REJECT`** (`has no endpoints`), qui renvoie un ICMP *port unreachable*. Le client obtient donc immédiatement un `Connection refused`, plutôt qu'un délai d'attente.

**Correction** (retour à `app: api` dans le fichier) :

```
PS> kubectl apply -f tp2/07-svc-api.yaml
service/api configured
PS> kubectl get endpointslices -l kubernetes.io/service-name=api
NAME        ADDRESSTYPE   PORTS   ENDPOINTS                                        AGE
api-xx8gg   IPv4          80      10.244.1.25,10.244.1.26,10.244.0.8 + 1 more...   112s
PS> kubectl exec test -- sh -c "wget -qO- -T 3 api | head -1"
Hostname: api-5bbc8bd6c5-2h5sz
```

**Question : quelle est la première chose à vérifier quand un Service « ne répond pas » ?**

**Ses endpoints** : `kubectl get endpointslices -l kubernetes.io/service-name=<svc>` (ou la ligne `Endpoints:` de `kubectl describe svc`). Une liste vide signifie que le Service ne trouve aucun Pod. Il faut alors comparer le **sélecteur** du Service avec les **labels** des Pods (`kubectl get pods --show-labels`), et vérifier que les Pods sont bien **`Ready`** : un Pod dont la readinessProbe échoue est retiré des endpoints. Si les endpoints sont présents, on vérifie ensuite que `targetPort` correspond bien au port d'écoute du container, puis le DNS et les NetworkPolicies.

### Exercice 5.5 – Portail exposé en NodePort

**Manifest `tp2/08-portal-nodeport.yaml`** (Deployment et Service dans le même fichier, séparés par `---`) :

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: portal
  labels:
    app: portal
    tier: frontend
spec:
  replicas: 2
  selector:
    matchLabels:
      app: portal
  template:
    metadata:
      labels:
        app: portal
        tier: frontend
    spec:
      containers:
      - name: nginx
        image: nginx:1.27
        ports:
        - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: portal
  labels:
    app: portal
    tier: frontend
spec:
  type: NodePort
  selector:
    app: portal
  ports:
  - name: http
    protocol: TCP
    port: 80
    targetPort: 80
    nodePort: 30080
```

```
PS> kubectl apply -f tp2/08-portal-nodeport.yaml
deployment.apps/portal created
service/portal created

PS> kubectl get deploy,pods,svc -l app=portal -o wide
NAME                     READY   UP-TO-DATE   AVAILABLE   AGE   CONTAINERS   IMAGES       SELECTOR
deployment.apps/portal   2/2     2            2           1s    nginx        nginx:1.27   app=portal

NAME                          READY   STATUS    RESTARTS   AGE   IP            NODE
pod/portal-7b6894cc49-4hsp8   1/1     Running   0          1s    10.244.1.27   tp2-m02
pod/portal-7b6894cc49-fhcmw   1/1     Running   0          1s    10.244.0.14   tp2

NAME             TYPE       CLUSTER-IP       EXTERNAL-IP   PORT(S)        AGE   SELECTOR
service/portal   NodePort   10.111.229.190   <none>        80:30080/TCP   1s    app=portal
```

Un Service NodePort est un ClusterIP **plus** un port ouvert sur chaque nœud : `80:30080/TCP` signifie ClusterIP:80 et NœudIP:30080.

**Accès via l'IP de chacun des deux nœuds :**

```
PS> minikube -p tp2 ssh -n tp2 -- "curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://192.168.58.2:30080"
HTTP 200
PS> minikube -p tp2 ssh -n tp2-m02 -- "curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://192.168.58.2:30080"
HTTP 200
PS> minikube -p tp2 ssh -n tp2-m02 -- "curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://192.168.58.3:30080"
HTTP 200
PS> kubectl exec test -- sh -c "wget -qO- -T 3 http://192.168.58.2:30080 | grep title; wget -qO- -T 3 http://192.168.58.3:30080 | grep title"
<title>Welcome to nginx!</title>
<title>Welcome to nginx!</title>
```

Le portail répond sur `192.168.58.2:30080` **et** sur `192.168.58.3:30080`, quel que soit le nœud d'où vient la requête.

**Accès depuis le poste Windows :**

```
PS> curl.exe -s -m 5 -o NUL -w "HTTP %{http_code}" http://192.168.58.2:30080
HTTP 000                                   ← délai dépassé

PS> minikube service portal -p tp2 -n tp2 --url
http://127.0.0.1:53215
! Comme vous utilisez un pilote Docker sur windows, le terminal doit être ouvert pour l'exécuter.
PS> curl.exe -s http://127.0.0.1:53215 | findstr title
<title>Welcome to nginx!</title>
```

Avec le driver Docker sous Windows, les nœuds sont des conteneurs, sur un réseau bridge (`192.168.58.0/24`) interne à la VM WSL2 de Docker Desktop. Ce réseau n'est **pas routé** depuis Windows, d'où l'échec direct. `minikube service --url` ouvre un tunnel (redirection de port SSH) entre `127.0.0.1:<port local>` sur Windows et le NodePort du nœud. C'est par ce tunnel que le navigateur accède au portail.

Accès au portail depuis le navigateur, via le tunnel `http://127.0.0.1:53215` → NodePort 30080 :

![Portail via NodePort dans le navigateur](captures/5.5-navigateur-nodeport.png)

**Règles NAT du NodePort sur le nœud `tp2-m02` :**

```
PS> minikube -p tp2 ssh -n tp2-m02 -- sudo iptables -t nat -L KUBE-NODEPORTS -n
Chain KUBE-NODEPORTS (1 references)
target                     prot opt source       destination
KUBE-EXT-4BUGYGN7G3A6XN6K  6    --  0.0.0.0/0    0.0.0.0/0    /* tp2/portal:http */ tcp dpt:30080

PS> minikube -p tp2 ssh -n tp2-m02 -- sudo iptables-save -t nat | Select-String "tp2/portal"
-A KUBE-NODEPORTS -p tcp -m comment --comment "tp2/portal:http" -m tcp --dport 30080 -j KUBE-EXT-4BUGYGN7G3A6XN6K
-A KUBE-EXT-4BUGYGN7G3A6XN6K -m comment --comment "masquerade traffic for tp2/portal:http external destinations" -j KUBE-MARK-MASQ
-A KUBE-SERVICES -d 10.111.229.190/32 -p tcp -m comment --comment "tp2/portal:http cluster IP" -m tcp --dport 80 -j KUBE-SVC-4BUGYGN7G3A6XN6K
-A KUBE-SVC-4BUGYGN7G3A6XN6K ! -s 10.244.0.0/16 -d 10.111.229.190/32 -p tcp -m comment --comment "tp2/portal:http cluster IP" -m tcp --dport 80 -j KUBE-MARK-MASQ
-A KUBE-SVC-4BUGYGN7G3A6XN6K -m comment --comment "tp2/portal:http -> 10.244.0.14:80" -m statistic --mode random --probability 0.50000000000 -j KUBE-SEP-WFF7KA476MSSVLOT
-A KUBE-SVC-4BUGYGN7G3A6XN6K -m comment --comment "tp2/portal:http -> 10.244.1.27:80" -j KUBE-SEP-6N7DEZ5MILILINVK
-A KUBE-SEP-WFF7KA476MSSVLOT -p tcp -m comment --comment "tp2/portal:http" -m tcp -j DNAT --to-destination 10.244.0.14:80
-A KUBE-SEP-6N7DEZ5MILILINVK -p tcp -m comment --comment "tp2/portal:http" -m tcp -j DNAT --to-destination 10.244.1.27:80

PS> minikube -p tp2 ssh -n tp2-m02 -- sudo iptables -t nat -L KUBE-POSTROUTING -n
Chain KUBE-POSTROUTING (1 references)
target      prot opt source      destination
RETURN      0    --  0.0.0.0/0   0.0.0.0/0    mark match ! 0x4000/0x4000
MARK        0    --  0.0.0.0/0   0.0.0.0/0    MARK xor 0x4000
MASQUERADE  0    --  0.0.0.0/0   0.0.0.0/0    /* kubernetes service traffic requiring SNAT */ random-fully
```

Chemin d'un paquet arrivant sur `NœudIP:30080` :

```
NœudIP:30080 ─► KUBE-NODEPORTS (dport 30080)
                  └─► KUBE-EXT-4BUG... ─► KUBE-MARK-MASQ (marque 0x4000)
                                        └─► KUBE-SVC-4BUG... ─ p=1/2 ─► DNAT 10.244.0.14:80 (Pod sur tp2)
                                                             └ reste ─► DNAT 10.244.1.27:80 (Pod sur tp2-m02)
               POSTROUTING ─► KUBE-POSTROUTING : marque 0x4000 → MASQUERADE (SNAT vers l'IP du nœud)
```

**Test d'un `nodePort: 25000` :**

```
PS> kubectl apply -f portal-25000.yaml      # même Service, nodePort: 25000
The Service "portal-25000" is invalid: spec.ports[0].nodePort: Invalid value: 25000: provided port is not in the valid range. The range of valid ports is 30000-32767
```

Remarque : un `kubectl apply --dry-run=server` du même fichier répond `created (server dry run)`. La vérification de la plage est faite par l'**allocateur de ports** de l'API Server au moment de l'enregistrement réel, et non par la validation de schéma. Le dry-run ne la déclenche donc pas.

**Questions :**

**Pourquoi le NodePort est-il accessible depuis les deux nœuds, même si un Pod n'y tourne pas ?**

kube-proxy tourne sur **chaque** nœud et y écrit **les mêmes règles** `KUBE-NODEPORTS` pour **tous** les Services NodePort du cluster, qu'un Pod ciblé soit présent localement ou non. La chaîne `KUBE-SVC` contient les endpoints de **tout le cluster** : un paquet reçu sur `tp2:30080` peut être DNATé vers un Pod de `tp2-m02`. Le paquet est alors routé vers l'autre nœud grâce aux routes podCIDR du CNI (vues en 0.1), et le SNAT (`MASQUERADE`) garantit que la réponse revient par le nœud d'entrée, pour être dé-NATée. C'est le comportement de `externalTrafficPolicy: Cluster` (par défaut). Avec `Local`, seuls les nœuds hébergeant un Pod répondraient, mais l'IP source du client serait préservée.

**Pourquoi le NodePort est-il déconseillé en production ? Quelle alternative le cours propose-t-il ?**

- **Plage de ports imposée et peu parlante** (30000-32767) : les utilisateurs devraient taper `http://intranet:30080`, et on ne peut pas exposer directement les ports 80/443.
- **Il faut connaître les IP des nœuds**, alors qu'ils sont éphémères (remplacement, autoscaling) : si le client vise un nœud qui tombe, l'accès est perdu. Il faut donc de toute façon un répartiteur externe devant.
- **Surface d'attaque** : le port est ouvert sur **tous** les nœuds, y compris le control-plane, ce qui impose de gérer le pare-feu de chaque nœud.
- **Un port par Service**, pas de routage HTTP par nom d'hôte ou chemin, pas de terminaison TLS centralisée. Le double saut (nœud d'entrée → autre nœud) et le SNAT font en plus perdre l'IP source du client.

Alternatives : un Service de type **LoadBalancer**, qui demande au fournisseur cloud (ou à MetalLB sur site) une IP externe stable devant les nœuds, et surtout un **Ingress** (ou la Gateway API), c'est-à-dire un point d'entrée HTTP/HTTPS unique (contrôleur nginx ou Traefik) qui route vers les Services ClusterIP selon le nom d'hôte ou le chemin, et termine le TLS. Le NodePort reste la brique sous-jacente du LoadBalancer.

**Que se passe-t-il si vous essayez le `nodePort: 25000` ?**

L'API Server refuse la création : `provided port is not in the valid range. The range of valid ports is 30000-32767`. La plage est définie par l'option `--service-node-port-range` de l'API Server (`30000-32767` par défaut). Elle évite les conflits avec les ports bien connus (< 1024) et les services système des nœuds (SSH 22, kubelet 10250…). On peut la modifier au démarrage de l'API Server, mais c'est rarement souhaitable.

### Exercice 5.6 – Port-forward

```
PS> kubectl port-forward svc/api 8080:80
Forwarding from 127.0.0.1:8080 -> 80
Forwarding from [::1]:8080 -> 80
PS> curl.exe -s http://localhost:8080      # ×3, depuis Windows
  Hostname: api-5bbc8bd6c5-b2l5j
  IP: 10.244.0.7
  Hostname: api-5bbc8bd6c5-b2l5j
  IP: 10.244.0.7
  Hostname: api-5bbc8bd6c5-b2l5j
  IP: 10.244.0.7

PS> kubectl port-forward pod/api-5bbc8bd6c5-2h5sz 8080:80
Forwarding from 127.0.0.1:8080 -> 80
Forwarding from [::1]:8080 -> 80
PS> curl.exe -s http://localhost:8080      # ×3
  Hostname: api-5bbc8bd6c5-2h5sz
  IP: 10.244.0.8
  Hostname: api-5bbc8bd6c5-2h5sz
  IP: 10.244.0.8
  Hostname: api-5bbc8bd6c5-2h5sz
  IP: 10.244.0.8
```

Observations :

- `port-forward` n'écoute que sur `127.0.0.1` / `[::1]` du poste : seul l'administrateur local peut l'utiliser.
- Même via `svc/api`, **toutes les requêtes arrivent au même Pod** (`b2l5j`) : kubectl résout le Service en **un** Pod au démarrage, puis ouvre un tunnel vers lui. Il n'y a **aucun load balancing** et le chemin ne passe pas par kube-proxy ni iptables.
- Le flux est encapsulé : `curl` → kubectl → API Server (HTTPS, flux multiplexé) → kubelet du nœud → port 80 dans le namespace réseau du Pod.

**Dans quels cas le port-forward est-il utile, et pourquoi ne pas l'utiliser pour exposer une application ?**

Il est utile pour **l'administration et le débogage ponctuels** : interroger une API ou une interface d'administration interne (base de données, Prometheus, tableau de bord) sans l'exposer, tester un Pod **précis** (par exemple celui mis en quarantaine en 3.2), ou vérifier une application avant de créer son Service ou son Ingress. L'accès est sécurisé par l'authentification et le RBAC de l'API Server : il faut avoir le droit `pods/portforward`.

Il ne convient pas pour exposer une application :

- le tunnel dépend d'un **processus kubectl** sur un poste : il s'arrête si le terminal se ferme ou si le Pod est recréé, et n'offre aucune haute disponibilité ;
- il est **lié à un seul Pod**, sans répartition de charge ni bascule ;
- **tout le trafic transite par l'API Server**, qui n'est pas conçu pour servir du trafic applicatif : ce serait un goulet d'étranglement et un risque pour le control-plane ;
- il est accessible uniquement en local (`127.0.0.1`), pour une seule personne.

Pour exposer une application, on utilise un Service (NodePort, LoadBalancer) ou un Ingress.

## Partie 6 : Namespaces

### Exercice 6.1 – Environnements dev et prod

**Manifests :**

- `tp2/09-namespaces-dev-prod.yaml` : les deux namespaces `dev` et `prod`, avec un label `environment`.
- `tp2/10-api-stack.yaml` : le Deployment `api` (2 replicas de `traefik/whoami:v1.11`, avec requests/limits, readinessProbe et RollingUpdate 1/0) et le Service ClusterIP `api`. Ce fichier ne contient **aucun champ `metadata.namespace`**.

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: dev
  labels:
    environment: dev
---
apiVersion: v1
kind: Namespace
metadata:
  name: prod
  labels:
    environment: prod
```

```powershell
kubectl apply -f tp2/09-namespaces-dev-prod.yaml
kubectl apply -f tp2/10-api-stack.yaml -n dev
kubectl apply -f tp2/10-api-stack.yaml -n prod
kubectl get deploy,svc,pods -n dev -o wide
kubectl get deploy,svc,pods -n prod -o wide
kubectl get svc -A -l app=api
```

```
PS> kubectl apply -f tp2/09-namespaces-dev-prod.yaml
namespace/dev created
namespace/prod created
PS> kubectl apply -f tp2/10-api-stack.yaml -n dev
deployment.apps/api created
service/api created
PS> kubectl apply -f tp2/10-api-stack.yaml -n prod
deployment.apps/api created
service/api created

PS> kubectl get deploy,svc,pods -n dev -o wide
NAME                  READY   UP-TO-DATE   AVAILABLE   AGE   CONTAINERS   IMAGES                 SELECTOR
deployment.apps/api   2/2     2            2           7s    whoami       traefik/whoami:v1.11   app=api

NAME          TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)   AGE   SELECTOR
service/api   ClusterIP   10.108.133.247   <none>        80/TCP    7s    app=api

NAME                       READY   STATUS    RESTARTS   AGE   IP            NODE
pod/api-5bbc8bd6c5-2t4qv   1/1     Running   0          7s    10.244.0.15   tp2
pod/api-5bbc8bd6c5-x45gz   1/1     Running   0          7s    10.244.1.28   tp2-m02

PS> kubectl get deploy,svc,pods -n prod -o wide
NAME                  READY   UP-TO-DATE   AVAILABLE   AGE   CONTAINERS   IMAGES                 SELECTOR
deployment.apps/api   0/2     2            0           6s    whoami       traefik/whoami:v1.11   app=api

NAME          TYPE        CLUSTER-IP    EXTERNAL-IP   PORT(S)   AGE   SELECTOR
service/api   ClusterIP   10.98.51.44   <none>        80/TCP    6s    app=api

NAME                       READY   STATUS    RESTARTS   AGE   IP            NODE
pod/api-5bbc8bd6c5-4272b   0/1     Running   0          6s    10.244.1.29   tp2-m02
pod/api-5bbc8bd6c5-b9wz9   0/1     Running   0          6s    10.244.0.16   tp2

PS> kubectl get svc -A -l app=api
NAMESPACE   NAME   TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)   AGE
dev         api    ClusterIP   10.108.133.247   <none>        80/TCP    14s
prod        api    ClusterIP   10.98.51.44      <none>        80/TCP    10s
tp2         api    ClusterIP   10.106.99.55     <none>        80/TCP    16m
```

Observations :

- Le même fichier, appliqué sans modification, a créé **trois** Services `api` (dans `tp2`, `dev` et `prod`), avec trois ClusterIP différentes, et autant de Deployments `api` indépendants.
- Les Pods de `prod` étaient encore `0/1` au moment de la commande : ils sont démarrés mais la readinessProbe n'a pas encore réussi (environ 6 s). Ils étaient `1/1` lors de la vérification suivante.
- Les trois ReplicaSets portent le **même pod-template-hash** (`5bbc8bd6c5`) : le hash ne dépend que du contenu du template de Pod, identique dans les trois namespaces. Les noms ne se heurtent pas, puisque chaque ReplicaSet vit dans son propre namespace.

**Questions :**

**Pourquoi peut-on avoir deux objets portant le même nom ?**

Le nom d'un objet n'est unique qu'**à l'intérieur de son namespace**. Pour l'API Server, l'identité complète d'un objet namespacé est le triplet (type, namespace, nom). Dans etcd, les clés sont de la forme `/registry/deployments/dev/api` et `/registry/deployments/prod/api` : ce sont deux objets distincts, avec deux UID différents. Le namespace joue le rôle d'un répertoire, ou d'une OU dans un annuaire : deux fichiers `api` peuvent coexister dans deux dossiers différents.

On peut donc déployer **le même manifest** dans plusieurs environnements sans le modifier. Le Service `api` de `dev` et celui de `prod` ont chacun leur propre ClusterIP, et leurs sélecteurs `app: api` ne voient que les Pods de leur propre namespace.

Seuls les objets **non namespacés** (Nodes, PersistentVolumes, Namespaces eux-mêmes, StorageClasses…) ont un nom unique dans tout le cluster.

**Quel champ du manifest aurait empêché ce déploiement multi-namespaces ?**

Le champ **`metadata.namespace`**. S'il était renseigné dans le fichier (par exemple `namespace: tp2`), `kubectl apply -f … -n dev` échouerait avec l'erreur `the namespace from the provided object "tp2" does not match the namespace "dev"`. Sans l'option `-n`, l'objet irait toujours dans le namespace écrit en dur. On laisse donc ce champ vide dans les manifests réutilisables, et le namespace est choisi au déploiement (`-n`, contexte kubectl, ou outil comme Kustomize ou Helm).

### Exercice 6.2 – Communication inter-namespaces

```powershell
kubectl run test -n dev --image=busybox:1.36 --restart=Never -- sleep 36000
kubectl get pods -n dev -o wide
kubectl get pods -n prod -o wide
kubectl exec -n dev test -- cat /etc/resolv.conf
kubectl exec -n dev test -- sh -c "wget -qO- api | grep -E 'Hostname|IP: 10'"
kubectl exec -n dev test -- sh -c "wget -qO- api.prod | grep -E 'Hostname|IP: 10'"
kubectl exec -n dev test -- sh -c "wget -qO- api.prod.svc.cluster.local | grep -E 'Hostname|IP: 10'"
```

```
PS> kubectl get pods -n dev -o wide
NAME                   READY   STATUS    RESTARTS   AGE    IP            NODE
api-5bbc8bd6c5-2t4qv   1/1     Running   0          3m5s   10.244.0.15   tp2
api-5bbc8bd6c5-x45gz   1/1     Running   0          3m5s   10.244.1.28   tp2-m02
test                   1/1     Running   0          5s     10.244.1.30   tp2-m02

PS> kubectl get pods -n prod -o wide
NAME                   READY   STATUS    RESTARTS   AGE    IP            NODE
api-5bbc8bd6c5-4272b   1/1     Running   0          3m3s   10.244.1.29   tp2-m02
api-5bbc8bd6c5-b9wz9   1/1     Running   0          3m3s   10.244.0.16   tp2

PS> kubectl exec -n dev test -- cat /etc/resolv.conf
search dev.svc.cluster.local svc.cluster.local cluster.local
nameserver 10.96.0.10
options ndots:5

PS> kubectl exec -n dev test -- sh -c "wget -qO- api | grep -E 'Hostname|IP: 10'"
Hostname: api-5bbc8bd6c5-2t4qv
IP: 10.244.0.15                                 ← Pod du namespace dev

PS> kubectl exec -n dev test -- sh -c "wget -qO- api.prod | grep -E 'Hostname|IP: 10'"
Hostname: api-5bbc8bd6c5-4272b
IP: 10.244.1.29                                 ← Pod du namespace prod

PS> kubectl exec -n dev test -- sh -c "wget -qO- api.prod.svc.cluster.local | grep -E 'Hostname|IP: 10'"
Hostname: api-5bbc8bd6c5-4272b
IP: 10.244.1.29                                 ← Pod du namespace prod
```

Observations :

- Le premier domaine de recherche du Pod `test` est `dev.svc.cluster.local` : c'est le kubelet qui génère le `resolv.conf` en fonction du namespace du Pod.
- **1. Appel à `api`** : la réponse vient de `10.244.0.15`, une IP de la liste des Pods de **dev**. Le nom court a été résolu en `api.dev.svc.cluster.local` (ClusterIP `10.108.133.247`).
- **2. Appel à l'API de prod** : `api.prod` et le FQDN `api.prod.svc.cluster.local` répondent tous deux avec `10.244.1.29`, un Pod de **prod**. Le Pod de `dev` a pu joindre la production **sans aucune restriction**.
- Les noms de Pods sont identiques d'un namespace à l'autre (même hash). C'est l'**IP** renvoyée par `whoami` qui permet d'identifier l'environnement qui a répondu.

**Questions :**

**Quelle forme de nom DNS faut-il utiliser pour joindre un Service d'un autre namespace ?**

Il faut **au minimum préciser le namespace** : `<service>.<namespace>`, par exemple `api.prod`. Le résolveur complète avec le suffixe de recherche `svc.cluster.local`. Dans un fichier de configuration, il vaut mieux écrire le FQDN complet, `api.prod.svc.cluster.local`, qui est sans ambiguïté et évite les requêtes DNS inutiles liées à `ndots:5`. Le nom court `api` désigne toujours le Service **du namespace du Pod client**, car le premier domaine de recherche est `dev.svc.cluster.local`.

**Les namespaces isolent-ils le réseau par défaut ? Un Pod de dev peut-il joindre les services de prod ? Quel objet permettra de filtrer ce trafic ?**

**Non.** Un namespace est une frontière **logique et administrative** (noms, droits RBAC, quotas), pas une frontière réseau. Le modèle réseau de Kubernetes est « plat » : tout Pod peut joindre n'importe quel autre Pod ou Service du cluster, quel que soit son namespace. L'appel à `api.prod` depuis `dev` fonctionne. En entreprise, c'est un vrai risque : un environnement de développement compromis pourrait atteindre la production.

Pour filtrer ce trafic, on utilise une **NetworkPolicy** : un pare-feu de niveau 3/4 déclaratif, basé sur les labels de Pods et de namespaces (par exemple, « dans `prod`, n'accepter que le trafic venant des Pods de `prod` »). Elle est appliquée par le **plugin CNI**, qui doit la prendre en charge (Calico, Cilium…). Le CNI kindnet de Minikube n'applique pas les NetworkPolicies : il faudrait démarrer le cluster avec `--cni=calico`.

### Exercice 6.3 – Suppression en cascade

```powershell
kubectl get all -n dev
kubectl get configmaps,serviceaccounts,endpointslices -n dev
kubectl delete namespace dev
kubectl get ns
kubectl get all -n dev
kubectl get all -n prod
```

**Inventaire avant suppression :**

```
PS> kubectl get all -n dev
NAME                       READY   STATUS    RESTARTS   AGE
pod/api-5bbc8bd6c5-2t4qv   1/1     Running   0          21m
pod/api-5bbc8bd6c5-x45gz   1/1     Running   0          21m
pod/test                   1/1     Running   0          18m

NAME          TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)   AGE
service/api   ClusterIP   10.108.133.247   <none>        80/TCP    21m

NAME                  READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/api   2/2     2            2           21m

NAME                             DESIRED   CURRENT   READY   AGE
replicaset.apps/api-5bbc8bd6c5   2         2         2       21m

PS> kubectl get configmaps,serviceaccounts,endpointslices -n dev
NAME                         DATA   AGE
configmap/kube-root-ca.crt   1      21m

NAME                     AGE
serviceaccount/default   21m

NAME                                       ADDRESSTYPE   PORTS   ENDPOINTS                 AGE
endpointslice.discovery.k8s.io/api-294pj   IPv4          80      10.244.1.28,10.244.0.15   21m
```

`kubectl get all` ne montre pas tout : il ne liste qu'une sélection de types (Pods, Services, Deployments, ReplicaSets…). Le namespace contient aussi des objets créés automatiquement par le cluster : le ConfigMap `kube-root-ca.crt` (certificat de l'autorité du cluster), le ServiceAccount `default` et l'EndpointSlice du Service.

**Suppression et vérification :**

```
PS> kubectl delete namespace dev
namespace "dev" deleted
PS> kubectl get ns
NAME              STATUS   AGE
default           Active   5h17m
kube-node-lease   Active   5h17m
kube-public       Active   5h17m
kube-system       Active   5h17m
prod              Active   22m
tp2               Active   3h52m
PS> kubectl get all -n dev
No resources found in dev namespace.
PS> kubectl get all -n prod
NAME                       READY   STATUS    RESTARTS   AGE
pod/api-5bbc8bd6c5-4272b   1/1     Running   0          22m
pod/api-5bbc8bd6c5-b9wz9   1/1     Running   0          22m

NAME          TYPE        CLUSTER-IP    EXTERNAL-IP   PORT(S)   AGE
service/api   ClusterIP   10.98.51.44   <none>        80/TCP    22m

NAME                  READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/api   2/2     2            2           22m

NAME                             DESIRED   CURRENT   READY   AGE
replicaset.apps/api-5bbc8bd6c5   2         2         2       22m
```

Une seule commande, sans aucune demande de confirmation, a supprimé les 9 objets listés ci-dessus. Le namespace `prod`, qui contient des objets portant exactement les mêmes noms, est intact.

**Question : qu'est-il advenu des Deployments, Pods et Services ? Quel risque opérationnel cela représente-t-il ?**

**Tout a été supprimé.** Supprimer un namespace supprime **tous les objets qu'il contient** : Deployments, ReplicaSets, Pods, Services, EndpointSlices, ConfigMaps, Secrets, ServiceAccounts, PersistentVolumeClaims… Le namespace passe d'abord à l'état `Terminating`. Le contrôleur de namespaces (dans le Controller Manager) supprime alors chaque type de ressource, puis retire le *finalizer* `kubernetes` et efface le namespace lui-même. Les Pods reçoivent le signal d'arrêt normal (`SIGTERM`, avec le délai de grâce), et kube-proxy retire les règles iptables des Services supprimés. Le namespace `prod`, lui, n'est pas affecté.

Le risque opérationnel est **majeur** :

- **Une seule commande détruit un environnement entier**, de façon **irréversible** : il n'y a ni corbeille ni confirmation. Une faute de frappe (`dev` / `prod`) ou une erreur de contexte kubectl (on se croit sur le cluster de test alors qu'on est sur la production) suffit.
- Les **données** liées peuvent être perdues : les PVC sont supprimées, et si le PV associé a la politique de récupération `Delete` (cas fréquent avec le provisionnement dynamique), le disque est détruit aussi.
- Les Secrets et ConfigMaps disparaissent avec le reste. Sans manifests versionnés dans Git, il faut tout reconstruire à la main.

Les parades : restreindre le droit `delete` sur les namespaces par **RBAC**, utiliser des clusters séparés (ou au moins des contextes clairement nommés) pour la production, garder **tous les manifests dans Git** (redéploiement en une commande, GitOps), sauvegarder etcd et les volumes (Velero), et préférer la politique `Retain` pour les PV de données critiques.

## Partie 7 : Volumes et persistance
### Exercice 7.1 – emptyDir : éphémère

On écrit un fichier `test.txt` dans le volume `emptyDir` du Pod `web-sidecar` (exercice 2.1). On n'utilise pas `index.html`, qui est réécrit toutes les 5 secondes par `writer`. On localise ensuite ce volume sur le nœud, puis on supprime et recrée le Pod.

```powershell
kubectl exec web-sidecar -c writer -- sh -c "echo 'Document de test 7.1' > /html/test.txt; ls -l /html"
kubectl exec web-sidecar -c web -- cat /usr/share/nginx/html/test.txt
$uid = kubectl get pod web-sidecar -o jsonpath="{.metadata.uid}"
$node = kubectl get pod web-sidecar -o jsonpath="{.spec.nodeName}"
minikube -p tp2 ssh -n $node -- sudo ls -l /var/lib/kubelet/pods/$uid/volumes/kubernetes.io~empty-dir/html
kubectl delete pod web-sidecar
kubectl apply -f tp2/02-pod-sidecar.yaml
kubectl wait --for=condition=Ready pod/web-sidecar --timeout=60s
kubectl exec web-sidecar -c writer -- ls -l /html
kubectl exec web-sidecar -c writer -- cat /html/test.txt
```

**Avant suppression :** écriture du fichier et localisation du volume sur le nœud.

```
PS> kubectl exec web-sidecar -c writer -- sh -c "echo 'Document de test 7.1' > /html/test.txt; ls -l /html"
-rw-r--r--    1 root     root            29 Dec  4 14:51 index.html
-rw-r--r--    1 root     root            21 Dec  4 14:51 test.txt

PS> kubectl exec web-sidecar -c web -- cat /usr/share/nginx/html/test.txt
Document de test 7.1

UID du Pod = d653be6f-0cb2-4ca0-b11c-8bf310db343a   nœud = tp2-m02

PS> minikube -p tp2 ssh -n tp2-m02 -- sudo ls -l /var/lib/kubelet/pods/d653be6f-0cb2-4ca0-b11c-8bf310db343a/volumes/kubernetes.io~empty-dir/html
-rw-r--r-- 1 root root 29 Dec  4 14:51 index.html
-rw-r--r-- 1 root root 21 Dec  4 14:51 test.txt
```

**Suppression et recréation du Pod :**

```
PS> kubectl delete pod web-sidecar
pod "web-sidecar" deleted from tp2 namespace

PS> minikube -p tp2 ssh -n tp2-m02 -- sudo ls /var/lib/kubelet/pods/d653be6f-0cb2-4ca0-b11c-8bf310db343a
ls: cannot access '/var/lib/kubelet/pods/d653be6f-...': No such file or directory

PS> kubectl apply -f tp2/02-pod-sidecar.yaml
pod/web-sidecar created
PS> kubectl get pod web-sidecar -o "custom-columns=NOM:.metadata.name,UID:.metadata.uid,NOEUD:.spec.nodeName"
NOM           UID                                    NOEUD
web-sidecar   b95546ae-ef3a-49e5-8894-4314bdb253d7   tp2-m02

PS> kubectl exec web-sidecar -c writer -- ls -l /html
-rw-r--r--    1 root     root            29 Dec  4 14:52 index.html

PS> kubectl exec web-sidecar -c writer -- cat /html/test.txt
cat: can't open '/html/test.txt': No such file or directory
```

Observations :

- Le volume `emptyDir` est un simple répertoire du nœud `tp2-m02`, rangé sous le répertoire du Pod (identifié par son **UID**), dans `/var/lib/kubelet/pods/`. Les deux containers y voient les mêmes fichiers.
- Dès la suppression du Pod, le kubelet supprime **tout** le répertoire `/var/lib/kubelet/pods/<UID>`, volume compris.
- Le Pod recréé porte le même nom, sur le même nœud, mais c'est un **nouvel objet** (UID `b95546ae…`) : il reçoit un `emptyDir` neuf et vide. Seul `index.html`, régénéré par `writer`, réapparaît. `test.txt` est perdu.

**Question : le fichier a-t-il survécu ? Quelle est la durée de vie d'un emptyDir ?**

**Non.** Après la recréation, le volume ne contient plus que l'`index.html` réécrit par `writer`, et `test.txt` a disparu.

Un `emptyDir` est créé **vide** au moment où le Pod est affecté à un nœud, sous la forme d'un simple répertoire sur le disque de ce nœud : `/var/lib/kubelet/pods/<UID du Pod>/volumes/kubernetes.io~empty-dir/<nom>`. Il a **exactement la durée de vie du Pod** :

- il **survit** aux redémarrages des containers (crash, `CrashLoopBackOff`), car le Pod, lui, existe toujours ;
- il est **supprimé définitivement** par le kubelet quand le Pod est supprimé, ou quand il est évincé ou replanifié ailleurs.

Le Pod recréé, même avec le même nom et le même manifest, est un **nouvel objet** (nouvel UID), qui reçoit un nouveau répertoire vide. L'`emptyDir` sert donc au partage de fichiers entre les containers d'un même Pod (sidecar), à un cache ou à un espace de travail temporaire. Jamais à des données à conserver. Avec `medium: Memory`, c'est même un tmpfs en RAM.

### Exercice 7.2 – hostPath : lié au nœud

**Manifest `tp2/11-pod-writer-host.yaml` :**

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: writer-host
  labels:
    app: writer-host
spec:
  containers:
  - name: writer
    image: busybox:1.36
    command: ["sh", "-c", "while true; do echo \"$(date) - $(hostname)\" >> /data/log.txt; sleep 5; done"]
    volumeMounts:
    - name: host-data
      mountPath: /data
  volumes:
  - name: host-data
    hostPath:
      path: /tmp/tp2-data
      type: DirectoryOrCreate
```

Un volume `hostPath` monte dans le container un répertoire **du système de fichiers du nœud** qui exécute le Pod. `DirectoryOrCreate` crée le répertoire s'il n'existe pas (permissions 0755, propriétaire root).

```powershell
kubectl apply -f tp2/11-pod-writer-host.yaml
kubectl get pod writer-host -o wide
$node = kubectl get pod writer-host -o jsonpath="{.spec.nodeName}"
$other = if ($node -eq "tp2") { "tp2-m02" } else { "tp2" }
minikube -p tp2 ssh -n $node -- "ls -ld /tmp/tp2-data; ls -l /tmp/tp2-data; tail -n 3 /tmp/tp2-data/log.txt"
minikube -p tp2 ssh -n $other -- "ls -l /tmp/tp2-data/log.txt"
```

```
PS> kubectl apply -f tp2/11-pod-writer-host.yaml
pod/writer-host created

PS> kubectl get pod writer-host -o wide
NAME          READY   STATUS    RESTARTS   AGE   IP            NODE
writer-host   1/1     Running   0          13s   10.244.1.32   tp2-m02

PS> minikube -p tp2 ssh -n tp2-m02 -- "ls -ld /tmp/tp2-data; ls -ln /tmp/tp2-data; ls -l /tmp/tp2-data; tail -n 3 /tmp/tp2-data/log.txt"
drwxr-xr-x 2 root root 60 Dec  4 14:52 /tmp/tp2-data
-rw-r--r-- 1 0 0 129 Dec  4 14:52 log.txt
-rw-r--r-- 1 root root 129 Dec  4 14:52 log.txt
Fri Dec  4 14:52:14 UTC 2026 - writer-host
Fri Dec  4 14:52:19 UTC 2026 - writer-host
Fri Dec  4 14:52:24 UTC 2026 - writer-host

PS> minikube -p tp2 ssh -n tp2 -- "ls -ld /tmp/tp2-data; ls -l /tmp/tp2-data/log.txt"
ls: cannot access '/tmp/tp2-data': No such file or directory
ls: cannot access '/tmp/tp2-data/log.txt': No such file or directory

PS> kubectl exec writer-host -- id
uid=0(root) gid=0(root) groups=0(root),10(wheel)
```

Observations :

1. **Nœud du Pod** : `tp2-m02`, choisi par le Scheduler.
2. **Sur ce nœud**, le répertoire `/tmp/tp2-data` a été créé automatiquement (`DirectoryOrCreate`, droits 755), et le fichier `log.txt` s'y remplit toutes les 5 s. Le fichier appartient à **root** (UID 0, GID 0) : le container busybox tourne en root (`id` → `uid=0`), et sans *user namespace*, l'UID 0 du container est **le même** UID 0 que sur le nœud. Le processus du container écrit donc sur le disque de l'hôte avec les droits root de l'hôte.
3. **Sur l'autre nœud** (`tp2`), le répertoire n'existe même pas : les données ne sont présentes que sur le nœud qui a exécuté le Pod.

**Questions :**

**Pourquoi le cours qualifie-t-il hostPath de « pas fiable » ? Que se passerait-il si le Pod était replanifié sur l'autre nœud ?**

Les données d'un `hostPath` sont écrites **sur le disque local d'un nœud précis** : elles sont liées à cette machine, pas au Pod. Or le Scheduler peut placer un Pod sur n'importe quel nœud, et le recréer ailleurs après une panne, un drain de maintenance, une éviction ou une simple suppression. S'il est replanifié sur l'autre nœud, le Pod y trouve un répertoire `/tmp/tp2-data` **vide**, ou créé pour l'occasion par `DirectoryOrCreate`. Il repart sans ses données, sans aucune erreur, alors que l'ancien fichier reste orphelin sur le premier nœud. Si deux Pods sur deux nœuds écrivent « au même endroit », chacun a en réalité sa propre copie divergente. Et si le nœud est détruit (autoscaling, réinstallation), les données disparaissent avec lui. Rien ne garantit donc la persistance du point de vue de l'application.

**Quel risque de sécurité présente un Pod qui monterait `/` ou `/var/run` du nœud en hostPath ?**

C'est une **évasion du container vers le nœud** :

- monter **`/`** donne accès en lecture et en écriture (le container tourne souvent en root) à **tout le système du nœud** : `/etc/shadow`, clés SSH, certificats et identifiants du kubelet (`/var/lib/kubelet`, `/etc/kubernetes`), binaires système. On peut y planter une porte dérobée, un cron ou une clé SSH, puis prendre le contrôle du nœud, et à partir des identifiants du kubelet, s'attaquer au reste du cluster ;
- monter **`/var/run`** expose les **sockets du runtime** (`containerd.sock`, `docker.sock`). Celui qui parle à cette socket peut lancer n'importe quel container privilégié sur le nœud, ce qui revient à être root sur l'hôte.

L'isolation des namespaces et des cgroups est alors entièrement contournée. C'est pourquoi on interdit `hostPath` aux applications via les **Pod Security Standards** (profils `baseline` et `restricted`) ou un contrôleur d'admission (Kyverno, OPA Gatekeeper), et qu'on le réserve aux agents système maîtrisés (collecteurs de logs, CNI, CSI), en lecture seule et sur des chemins précis.
### Exercice 7.3 – PersistentVolume et PersistentVolumeClaim : le serveur de fichiers

Le workflow sépare deux rôles :

```
Administrateur                       Développeur / application
     │                                         │
  PersistentVolume  pv-files  ◄── liaison ──  PersistentVolumeClaim  pvc-files
  (1Gi, RWO, manual, hostPath)   (binding)    (500Mi, RWO, manual)  namespace tp2
  objet de niveau CLUSTER                          │
                                                   ▼
                                    Deployment files → Pod nginx
                                    volume: persistentVolumeClaim: pvc-files
                                    monté sur /usr/share/nginx/html
```

**Manifest `tp2/12-pv-pvc-files.yaml` :**

```yaml
apiVersion: v1
kind: PersistentVolume
metadata:
  name: pv-files
  labels:
    app: files
spec:
  capacity:
    storage: 1Gi
  accessModes:
  - ReadWriteOnce
  persistentVolumeReclaimPolicy: Retain
  storageClassName: manual
  hostPath:
    path: /tmp/pv-files
    type: DirectoryOrCreate
  nodeAffinity:
    required:
      nodeSelectorTerms:
      - matchExpressions:
        - key: kubernetes.io/hostname
          operator: In
          values:
          - tp2-m02
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: pvc-files
  labels:
    app: files
spec:
  accessModes:
  - ReadWriteOnce
  storageClassName: manual
  resources:
    requests:
      storage: 500Mi
```

Choix techniques :

- `persistentVolumeReclaimPolicy: Retain` : si la PVC est supprimée, le PV et ses données sont conservés, et l'administrateur doit les récupérer manuellement.
- `nodeAffinity` sur le PV : un volume `hostPath` n'existe que sur **un** nœud. En le déclarant, on indique au Scheduler (plugin VolumeBinding) qu'un Pod utilisant ce volume doit **toujours** être placé sur `tp2-m02`. Sans cette contrainte, le Pod recréé à l'étape 7 aurait pu partir sur `tp2` et y trouver un répertoire vide : c'est exactement le problème de l'exercice 7.2.

**Manifest `tp2/13-deploy-files.yaml`** (Deployment et Service ClusterIP `files`, pour tester l'accès par le réseau) :

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: files
  labels:
    app: files
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: files
  template:
    metadata:
      labels:
        app: files
    spec:
      containers:
      - name: nginx
        image: nginx:1.27
        ports:
        - containerPort: 80
        volumeMounts:
        - name: documents
          mountPath: /usr/share/nginx/html
      volumes:
      - name: documents
        persistentVolumeClaim:
          claimName: pvc-files
---
apiVersion: v1
kind: Service
metadata:
  name: files
  labels:
    app: files
spec:
  type: ClusterIP
  selector:
    app: files
  ports:
  - name: http
    port: 80
    targetPort: 80
```

La stratégie `Recreate` est un cas d'usage réel, cité en 4.3 : avec un volume `ReadWriteOnce`, l'ancien Pod doit libérer le volume avant que le nouveau ne le monte.

**Étapes 1 à 3 : création et liaison**

```
PS> kubectl get storageclass
NAME                 PROVISIONER                RECLAIMPOLICY   VOLUMEBINDINGMODE   ALLOWVOLUMEEXPANSION   AGE
standard (default)   k8s.io/minikube-hostpath   Delete          Immediate           false                  5h21m

PS> kubectl apply -f tp2/12-pv-pvc-files.yaml
persistentvolume/pv-files created
persistentvolumeclaim/pvc-files created

PS> kubectl get pv pv-files
NAME       CAPACITY   ACCESS MODES   RECLAIM POLICY   STATUS   CLAIM           STORAGECLASS   AGE
pv-files   1Gi        RWO            Retain           Bound    tp2/pvc-files   manual         3s

PS> kubectl get pvc pvc-files
NAME        STATUS   VOLUME     CAPACITY   ACCESS MODES   STORAGECLASS   AGE
pvc-files   Bound    pv-files   1Gi        RWO            manual         3s

PS> kubectl describe pvc pvc-files
Status:        Bound
Volume:        pv-files
Annotations:   pv.kubernetes.io/bind-completed: yes
               pv.kubernetes.io/bound-by-controller: yes
Finalizers:    [kubernetes.io/pvc-protection]
Capacity:      1Gi
Used By:       <none>
Events:
  Warning  ProvisioningFailed  3s    persistentvolume-controller  storageclass.storage.k8s.io "manual" not found
```

Observations :

- Les deux objets sont `Bound` **des deux côtés** : le PV indique sa réclamation (`CLAIM tp2/pvc-files`), et la PVC indique son volume (`VOLUME pv-files`). La liaison est faite par le contrôleur `persistentvolume-controller` du Controller Manager (`bound-by-controller: yes`).
- La liaison est **exclusive** (relation 1 pour 1) : le PV est maintenant réservé à cette PVC.
- Le PV n'a pas de namespace (objet de cluster), alors que la PVC est dans `tp2`.
- L'avertissement `ProvisioningFailed … "manual" not found` est transitoire : il n'existe pas d'objet StorageClass `manual`, donc le contrôleur ne peut pas provisionner dynamiquement. Il trouve en revanche un PV statique compatible (même classe `manual`, mode RWO, capacité suffisante) et l'utilise. La PVC passe à `Bound` dans la foulée.
- Le finalizer `kubernetes.io/pvc-protection` empêche de supprimer réellement une PVC tant qu'un Pod l'utilise.

**Étapes 4 à 6 : déploiement de `files`, dépôt de `pra.txt`, vérification**

```
PS> kubectl apply -f tp2/13-deploy-files.yaml
deployment.apps/files created
service/files created

PS> kubectl get pods -l app=files -o wide
NAME                    READY   STATUS    RESTARTS   AGE   IP            NODE
files-6894b866f-wkg8x   1/1     Running   0          1s    10.244.1.33   tp2-m02

PS> kubectl exec deploy/files -- sh -c "echo 'Procedure PRA v1' > /usr/share/nginx/html/pra.txt; ls -l /usr/share/nginx/html"
-rw-r--r-- 1 root root 17 Dec  4 14:53 pra.txt

PS> minikube -p tp2 ssh -n tp2-m02 -- "ls -l /tmp/pv-files; cat /tmp/pv-files/pra.txt"
-rw-r--r-- 1 root root 17 Dec  4 14:53 pra.txt
Procedure PRA v1

PS> kubectl exec test -- wget -qO- http://files/pra.txt
Procedure PRA v1

PS> kubectl describe pvc pvc-files | Select-String "Used By"
Used By:       files-6894b866f-wkg8x
```

Le document écrit par le Pod se retrouve bien dans `/tmp/pv-files` sur le nœud `tp2-m02`, et nginx le sert par le Service `files`. La PVC est maintenant `Used By` le Pod.

**Étape 7 : suppression du Pod, recréation, vérification**

```
PS> kubectl delete pod files-6894b866f-wkg8x
pod "files-6894b866f-wkg8x" deleted from tp2 namespace
PS> kubectl rollout status deployment/files --timeout=90s
deployment "files" successfully rolled out
PS> kubectl get pods -l app=files -o wide
NAME                    READY   STATUS    RESTARTS   AGE   IP            NODE
files-6894b866f-ww2x9   1/1     Running   0          3s    10.244.1.34   tp2-m02
PS> kubectl exec test -- wget -qO- http://files/pra.txt
Procedure PRA v1
```

Le Deployment a recréé un Pod (nouveau nom, nouvelle IP), replacé sur `tp2-m02` grâce à la `nodeAffinity` du PV. Il remonte la même PVC, donc le même répertoire : **le document est toujours servi**.

**Bonus : seconde PVC alors que le PV est déjà lié**

```
PS> kubectl apply -f tp2/12b-pvc-bonus.yaml      # pvc-files-2 : 500Mi, RWO, manual
persistentvolumeclaim/pvc-files-2 created
PS> kubectl get pvc
NAME          STATUS    VOLUME     CAPACITY   ACCESS MODES   STORAGECLASS   AGE
pvc-files     Bound     pv-files   1Gi        RWO            manual         38s
pvc-files-2   Pending                                        manual         5s
PS> kubectl describe pvc pvc-files-2
Status:        Pending
  Warning  ProvisioningFailed  5s    persistentvolume-controller  storageclass.storage.k8s.io "manual" not found
PS> kubectl delete -f tp2/12b-pvc-bonus.yaml
persistentvolumeclaim "pvc-files-2" deleted from tp2 namespace
```

La seconde PVC reste **`Pending`** indéfiniment. Un PV ne peut être lié qu'à **une seule** PVC (liaison exclusive, même s'il reste de la place : 1Gi pour 500Mi), et aucune StorageClass `manual` ne permet de provisionner un nouveau volume à la demande. Elle passerait à `Bound` automatiquement dès qu'un nouveau PV compatible serait créé. C'est ce que fait le provisionnement dynamique de la StorageClass `standard`.

**Questions :**

**La PVC demande 500Mi et le PV offre 1Gi : quelle capacité est réellement attribuée ?**

**1Gi**, comme le montre la colonne `CAPACITY` de la PVC. La liaison se fait **par volume entier** : le contrôleur choisit le plus petit PV compatible qui satisfait la demande (≥ 500Mi), et la PVC obtient la **totalité** du PV. On ne peut pas découper un PV entre plusieurs PVC : les 500Mi restants ne sont utilisables par personne d'autre. C'est la limite du provisionnement statique (gaspillage), que résout le provisionnement dynamique, avec un volume créé à la taille exacte demandée.

Avec un `hostPath`, la taille n'est d'ailleurs **qu'une étiquette** : aucun quota n'est appliqué, et le Pod peut écrire jusqu'à remplir le disque du nœud.

**Le document a-t-il survécu ? Pourquoi, contrairement à l'exercice 7.1 ?**

**Oui.** En 7.1, l'`emptyDir` faisait **partie du Pod** : son répertoire était créé et détruit avec le Pod (sous `/var/lib/kubelet/pods/<UID>/`). Ici, le stockage est un **objet indépendant** dont le cycle de vie est découplé du Pod :

- le PV (`/tmp/pv-files`) et la PVC existent **avant** le Pod et lui **survivent** ;
- le Pod ne fait que **référencer** la PVC par son nom (`claimName: pvc-files`). À sa suppression, le kubelet démonte le volume sans toucher aux données ;
- le nouveau Pod du Deployment référence la même PVC, donc le même PV, donc les mêmes fichiers.

La PVC est le « ticket » qui relie durablement l'application à son stockage, quel que soit le nombre de Pods créés et détruits.

**Pourquoi un PV de type hostPath reste-t-il inadapté à un vrai cluster multi-nœuds ? Quels backends de stockage le cours cite-t-il ?**

Parce que les données restent **physiquement sur un seul nœud** :

- **Pas de mobilité** : sans `nodeAffinity`, un Pod replanifié sur un autre nœud retrouve un répertoire vide. Avec `nodeAffinity` (notre cas), le Pod est **cloué** sur ce nœud : si `tp2-m02` tombe ou est mis en maintenance, le serveur de fichiers ne peut redémarrer nulle part, et c'est un point unique de défaillance.
- **Pas de partage** : impossible d'avoir plusieurs replicas répartis sur plusieurs nœuds qui lisent les mêmes fichiers.
- **Pas de protection** : ni réplication, ni snapshot, ni quota. La panne du disque du nœud fait perdre les données. C'est aussi un risque de sécurité, puisque c'est un accès direct au système de fichiers de l'hôte (7.2).
- C'est du provisionnement **manuel**, qui ne passe pas à l'échelle.

En production, on utilise un stockage **réseau ou distribué**, accessible depuis n'importe quel nœud et généralement provisionné dynamiquement par un pilote **CSI** via une StorageClass :

- stockage en mode fichier partagé : **NFS**, CephFS, Azure Files, Amazon EFS (accès `ReadWriteMany`) ;
- stockage en mode bloc : **Ceph RBD** (Rook), **iSCSI** ou Fibre Channel sur une baie SAN, Longhorn ;
- disques cloud : AWS EBS, GCE Persistent Disk, Azure Disk.

Le disque suit alors le Pod sur n'importe quel nœud. Il est détaché et rattaché automatiquement en cas de replanification.

## Partie 8 : Scheduling

Rappel du fonctionnement du **Scheduler** : il surveille via l'API Server les Pods dont `spec.nodeName` est vide. Pour chacun, il **filtre** les nœuds éligibles (ressources suffisantes, nodeSelector, affinités, taints…), puis **note** les nœuds restants (répartition, préférences d'affinité…). Il écrit enfin le nœud choisi dans `spec.nodeName` : c'est le *binding*, qui produit l'event `Scheduled`. Le kubelet du nœud désigné voit alors le Pod et le démarre.

### Exercice 8.1 – nodeName

**Manifest `tp2/14-pod-nodename.yaml` :**

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: pinned
  labels:
    exercice: "8.1"
spec:
  nodeName: tp2-m02
  containers:
  - name: nginx
    image: nginx:1.27
---
apiVersion: v1
kind: Pod
metadata:
  name: ghost
  labels:
    exercice: "8.1"
spec:
  nodeName: noeud-inexistant
  containers:
  - name: nginx
    image: nginx:1.27
```

```
PS> kubectl apply -f tp2/14-pod-nodename.yaml
pod/pinned created
pod/ghost created

PS> kubectl get pods -l exercice=8.1 -o wide
NAME     READY   STATUS    RESTARTS   AGE   IP            NODE
ghost    0/1     Pending   0          9s    <none>        noeud-inexistant
pinned   1/1     Running   0          9s    10.244.1.35   tp2-m02

PS> kubectl get events --field-selector involvedObject.name=pinned --sort-by=.lastTimestamp
LAST SEEN   TYPE     REASON    OBJECT       MESSAGE
8s          Normal   Pulled    pod/pinned   Container image "nginx:1.27" already present on machine
8s          Normal   Created   pod/pinned   Container created
8s          Normal   Started   pod/pinned   Container started

PS> kubectl describe pod ghost
Node:             noeud-inexistant/
Status:           Pending
IP:
Events:                      <none>

PS> kubectl get events --field-selector involvedObject.name=ghost
No resources found in tp2 namespace.
```

Environ 75 secondes plus tard, le Pod `ghost` avait disparu de lui-même :

```
PS> kubectl get pods -l exercice=8.1 -o wide
NAME     READY   STATUS    RESTARTS   AGE   IP            NODE
pinned   1/1     Running   0          75s   10.244.1.35   tp2-m02
```

Observations :

- `pinned` tourne bien sur `tp2-m02`, mais ses events ne contiennent **aucun** `Scheduled` émis par `default-scheduler` : ils commencent directement par le kubelet (`Pulled`, `Created`, `Started`). Le Scheduler n'a pas été sollicité.
- `ghost` affiche `NODE noeud-inexistant`, reste `Pending` sans IP, et n'a **aucun event** : aucun kubelet ne correspond à ce nom, donc personne ne prend le Pod en charge, et personne ne signale le problème.
- Le Pod a ensuite été supprimé automatiquement par le **garbage collector de Pods** (contrôleur `podgc` du Controller Manager), qui efface les Pods affectés à un nœud qui n'existe pas (*orphaned pods*).

**Questions :**

**Quel est l'état du second Pod ? Le Scheduler est-il intervenu ?**

Le Pod `ghost` est resté en **`Pending`** (`0/1`, sans IP, sans container créé), sans aucun event, puis il a été supprimé automatiquement par le contrôleur `podgc`. Le **Scheduler n'est pas intervenu** : il ne traite que les Pods dont `spec.nodeName` est vide. Ici, le champ est déjà rempli, donc le Pod est considéré comme « déjà placé », et aucune vérification (existence du nœud, ressources disponibles, contraintes) n'est faite. Même chose pour `pinned`, dont les events ne montrent pas de `Scheduled`.

**Pourquoi le cours déconseille-t-il `nodeName` ?**

- **Il court-circuite le Scheduler** : aucune vérification des ressources (CPU, mémoire), des taints, ni de l'existence même du nœud. Une faute de frappe donne un Pod bloqué sans message d'erreur explicite, et un nœud saturé reçoit quand même le Pod, qui peut alors être rejeté par le kubelet (`OutOfcpu`, `OutOfmemory`).
- **Il couple le manifest à un nom de machine** : les nœuds sont éphémères (remplacement, autoscaling, renommage). Si le nœud disparaît, le Pod ne peut aller nulle part, ce qui va à l'encontre de la résilience recherchée avec Kubernetes.
- **Pas de haute disponibilité** : tous les replicas d'un Deployment avec `nodeName` se retrouvent sur la même machine.

On lui préfère des contraintes **basées sur des labels** (nodeSelector, nodeAffinity), qui laissent le Scheduler choisir parmi un ensemble de nœuds. `nodeName` reste réservé au débogage, ou aux outils qui font leur propre ordonnancement.

### Exercice 8.2 – nodeSelector

**Manifest `tp2/15-nodeselector.yaml`** (Deployment `fast-app` et Pod `nvme`) :

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: fast-app
  labels:
    app: fast-app
    exercice: "8.2"
spec:
  replicas: 3
  selector:
    matchLabels:
      app: fast-app
  template:
    metadata:
      labels:
        app: fast-app
        exercice: "8.2"
    spec:
      nodeSelector:
        disk: ssd
      containers:
      - name: nginx
        image: nginx:1.27
---
apiVersion: v1
kind: Pod
metadata:
  name: nvme
  labels:
    exercice: "8.2"
spec:
  nodeSelector:
    disk: nvme
  containers:
  - name: nginx
    image: nginx:1.27
```

**1. et 2. Label `disk=ssd` sur le second nœud, puis Deployment `fast-app` :**

```
PS> kubectl label node tp2-m02 disk=ssd
node/tp2-m02 labeled

PS> kubectl get nodes -L disk
NAME      STATUS   ROLES           AGE     VERSION   DISK
tp2       Ready    control-plane   5h24m   v1.37.0
tp2-m02   Ready    <none>          5h23m   v1.37.0   ssd

PS> kubectl apply -f tp2/15-nodeselector.yaml
deployment.apps/fast-app created
pod/nvme created

PS> kubectl get pods -l app=fast-app -o wide
NAME                        READY   STATUS    RESTARTS   AGE   IP            NODE
fast-app-797c964674-6mb58   1/1     Running   0          4s    10.244.1.38   tp2-m02
fast-app-797c964674-75nxs   1/1     Running   0          4s    10.244.1.36   tp2-m02
fast-app-797c964674-jht7l   1/1     Running   0          4s    10.244.1.37   tp2-m02
```

Les **3 replicas** sont sur `tp2-m02`, le seul nœud qui porte `disk=ssd`. D'habitude, le Scheduler répartit les Pods entre les nœuds (exercices 4.1 et 5.1). Ici, `tp2` a été éliminé dès la phase de filtrage.

**3. Pod avec `nodeSelector: disk=nvme` :**

```
PS> kubectl get pod nvme -o wide
NAME   READY   STATUS    RESTARTS   AGE   IP       NODE     NOMINATED NODE
nvme   0/1     Pending   0          4s    <none>   <none>   <none>

PS> kubectl describe pod nvme
Status:           Pending
Node-Selectors:              disk=nvme
Events:
  Warning  FailedScheduling  4s    default-scheduler  0/2 nodes are available: 2 node(s) didn't match Pod's node affinity/selector. preemption: 0/2 nodes are available: 2 Preemption is not helpful for scheduling.
```

**Ajout du label `disk=nvme` sur le premier nœud :**

```
PS> kubectl label node tp2 disk=nvme
node/tp2 labeled

PS> kubectl get pod nvme -o wide
NAME   READY   STATUS    RESTARTS   AGE   IP            NODE
nvme   1/1     Running   0          16s   10.244.0.17   tp2

PS> kubectl get events --field-selector involvedObject.name=nvme --sort-by=.lastTimestamp
LAST SEEN   TYPE      REASON             OBJECT     MESSAGE
16s         Warning   FailedScheduling   pod/nvme   0/2 nodes are available: 2 node(s) didn't match Pod's node affinity/selector. [...]
6s          Normal    Scheduled          pod/nvme   Successfully assigned tp2/nvme to tp2
6s          Normal    Pulled             pod/nvme   Container image "nginx:1.27" already present on machine
6s          Normal    Created            pod/nvme   Container created
6s          Normal    Started            pod/nvme   Container started
```

**Questions :**

**Dans quel état est le Pod nvme ? Quel message trouvez-vous dans ses events ?**

Il est **`Pending`**, sans nœud ni IP. Cette fois, contrairement à `ghost` (8.1), le Scheduler a bien traité le Pod, et il explique son échec par un event `FailedScheduling` : `0/2 nodes are available: 2 node(s) didn't match Pod's node affinity/selector`. Aucun des 2 nœuds ne porte `disk=nvme`. Il précise aussi que la préemption, c'est-à-dire évincer des Pods moins prioritaires pour faire de la place, ne servirait à rien : le problème n'est pas un manque de ressources.

**Que se passe-t-il si vous ajoutez ensuite le label `disk=nvme` à un nœud ?**

Le Pod est **planifié automatiquement**, quelques secondes après l'ajout du label, sans aucune intervention sur le Pod. Le Pod non planifiable reste dans la file d'attente du Scheduler, qui retente le placement à chaque changement pertinent dans le cluster (ici, la modification des labels d'un nœud). Les events montrent la séquence `FailedScheduling` → `Scheduled … to tp2` → démarrage par le kubelet. C'est la logique déclarative : l'état souhaité est atteint dès que les conditions le permettent.

### Exercice 8.3 – Node Affinity

**Manifest `tp2/16-deploy-affinity-app.yaml` :**

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: affinity-app
  labels:
    app: affinity-app
    exercice: "8.3"
spec:
  replicas: 4
  selector:
    matchLabels:
      app: affinity-app
  template:
    metadata:
      labels:
        app: affinity-app
        exercice: "8.3"
    spec:
      affinity:
        nodeAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
            nodeSelectorTerms:
            - matchExpressions:
              - key: environment
                operator: In
                values: ["prod", "staging"]
          preferredDuringSchedulingIgnoredDuringExecution:
          - weight: 100
            preference:
              matchExpressions:
              - key: environment
                operator: In
                values: ["prod"]
      containers:
      - name: nginx
        image: nginx:1.27
```

- `required…` : c'est un **filtre**. Seuls les nœuds dont `environment` vaut `prod` **ou** `staging` sont éligibles (opérateur set-based `In`).
- `preferred…` avec `weight: 100` : c'est un **bonus de score** (de 1 à 100) pour les nœuds `environment=prod`, ajouté aux autres critères de notation du Scheduler.

```
PS> kubectl label node tp2 environment=prod
node/tp2 labeled
PS> kubectl label node tp2-m02 environment=staging
node/tp2-m02 labeled
PS> kubectl get nodes -L environment,disk
NAME      STATUS   ROLES           AGE     VERSION   ENVIRONMENT   DISK
tp2       Ready    control-plane   5h24m   v1.37.0   prod          nvme
tp2-m02   Ready    <none>          5h24m   v1.37.0   staging       ssd

PS> kubectl apply -f tp2/16-deploy-affinity-app.yaml
deployment.apps/affinity-app created

PS> kubectl get pods -l app=affinity-app -o wide
NAME                           READY   STATUS    RESTARTS   AGE   IP            NODE
affinity-app-595ff6776-cbd8f   1/1     Running   0          3s    10.244.0.21   tp2
affinity-app-595ff6776-lxr9p   1/1     Running   0          3s    10.244.0.20   tp2
affinity-app-595ff6776-tdzrz   1/1     Running   0          3s    10.244.0.18   tp2
affinity-app-595ff6776-xcr2n   1/1     Running   0          3s    10.244.0.19   tp2
```

Les deux nœuds passent le filtre obligatoire, mais le bonus de 100 points de la préférence l'emporte sur le critère de répartition : les **4 replicas** vont sur le nœud `prod` (`tp2`), qui dispose de ressources suffisantes. Une préférence n'est pas une garantie : si `tp2` était saturé, les Pods iraient sur `tp2-m02` (staging), toujours autorisé.

**Bonus – `IgnoredDuringExecution` : retrait du label `environment` d'un nœud qui héberge des Pods**

```
PS> kubectl label node tp2 environment-
node/tp2 unlabeled
PS> kubectl get nodes -L environment
NAME      STATUS   ROLES           AGE     VERSION   ENVIRONMENT
tp2       Ready    control-plane   5h24m   v1.37.0
tp2-m02   Ready    <none>          5h24m   v1.37.0   staging

PS> kubectl get pods -l app=affinity-app -o wide          # 10 s plus tard
NAME                           READY   STATUS    RESTARTS   AGE   IP            NODE
affinity-app-595ff6776-cbd8f   1/1     Running   0          21s   10.244.0.21   tp2
affinity-app-595ff6776-lxr9p   1/1     Running   0          21s   10.244.0.20   tp2
affinity-app-595ff6776-tdzrz   1/1     Running   0          21s   10.244.0.18   tp2
affinity-app-595ff6776-xcr2n   1/1     Running   0          21s   10.244.0.19   tp2

PS> kubectl scale deployment affinity-app --replicas=6
deployment.apps/affinity-app scaled
PS> kubectl get pods -l app=affinity-app -o wide
NAME                           READY   STATUS    RESTARTS   AGE   IP            NODE
affinity-app-595ff6776-cbd8f   1/1     Running   0          24s   10.244.0.21   tp2
affinity-app-595ff6776-g8wsg   1/1     Running   0          2s    10.244.1.40   tp2-m02
affinity-app-595ff6776-hlq8t   1/1     Running   0          2s    10.244.1.39   tp2-m02
affinity-app-595ff6776-lxr9p   1/1     Running   0          24s   10.244.0.20   tp2
affinity-app-595ff6776-tdzrz   1/1     Running   0          24s   10.244.0.18   tp2
affinity-app-595ff6776-xcr2n   1/1     Running   0          24s   10.244.0.19   tp2
```

`IgnoredDuringExecution` signifie que la règle n'est évaluée **qu'au moment du placement** (*DuringScheduling*), et **ignorée ensuite** pendant l'exécution du Pod. Après le retrait du label, le nœud `tp2` ne satisfait plus la règle obligatoire, mais les 4 Pods qui y tournent ne sont **ni évincés ni déplacés**. En revanche, les **nouveaux** Pods créés par le passage à 6 replicas ne peuvent plus aller sur `tp2` : ils sont placés sur `tp2-m02`, le seul nœud encore éligible (`staging`), alors même que la préférence `prod` n'est plus satisfiable nulle part. Pour « rééquilibrer », il faudrait recréer les Pods (`kubectl rollout restart`) ou utiliser un outil comme le Descheduler.

**Nettoyage de la partie :**

```
PS> kubectl label node tp2 disk-
node/tp2 unlabeled
PS> kubectl label node tp2-m02 disk- environment-
node/tp2-m02 unlabeled
PS> kubectl get nodes -L disk,environment
NAME      STATUS   ROLES           AGE     VERSION   DISK   ENVIRONMENT
tp2       Ready    control-plane   5h25m   v1.37.0
tp2-m02   Ready    <none>          5h24m   v1.37.0

PS> kubectl delete -f tp2/16-deploy-affinity-app.yaml -f tp2/15-nodeselector.yaml -f tp2/14-pod-nodename.yaml --wait=false
deployment.apps "affinity-app" deleted from tp2 namespace
deployment.apps "fast-app" deleted from tp2 namespace
pod "nvme" deleted from tp2 namespace
pod "pinned" deleted from tp2 namespace
Error from server (NotFound): error when deleting "tp2/14-pod-nodename.yaml": pods "ghost" not found
```

L'erreur `NotFound` sur `ghost` confirme qu'il avait déjà été supprimé par le contrôleur `podgc`.

**Questions :**

**Quelle est la différence entre une règle d'affinité obligatoire et une règle préférentielle ?**

| | `requiredDuringScheduling…` (obligatoire) | `preferredDuringScheduling…` (préférentielle) |
|---|---|---|
| Rôle dans le Scheduler | **Filtre** : élimine les nœuds non conformes | **Score** : bonus (poids de 1 à 100) pour les nœuds conformes |
| Si aucun nœud ne correspond | Pod **`Pending`** (`FailedScheduling`) | Pod placé quand même sur un autre nœud éligible |
| Nature | Contrainte stricte (« doit ») | Souhait (« de préférence ») |
| Combinaison | Plusieurs `nodeSelectorTerms` = OU, plusieurs `matchExpressions` = ET | Plusieurs préférences : les poids s'additionnent |

Dans notre cas, la règle obligatoire garantit que l'application ne tourne **jamais** hors des environnements `prod` et `staging`. La préférence oriente les Pods vers `prod`, sans rendre l'application indisponible si `prod` est saturé ou en panne.

**Quel avantage apporte nodeAffinity par rapport à nodeSelector ?**

`nodeSelector` ne sait exprimer qu'une **égalité stricte** (`clé=valeur`) combinée en ET, et c'est toujours une obligation. `nodeAffinity` apporte :

- des **opérateurs riches** : `In`, `NotIn`, `Exists`, `DoesNotExist`, `Gt`, `Lt`. Par exemple, « prod OU staging », « pas sur les nœuds GPU », « tout nœud ayant le label `ssd` », « génération de CPU > 3 » ;
- le choix entre **obligatoire et préférentiel**, avec des poids, pour exprimer une préférence sans risquer de bloquer le déploiement ;
- des **OU logiques** entre plusieurs termes.

Il s'appuie sur la même base que les affinités entre Pods (`podAffinity` / `podAntiAffinity`), qui permettent par exemple de répartir les replicas sur des nœuds différents.

**Donnez un cas concret d'utilisation en infrastructure.**

Quelques cas typiques :

- **Séparation des environnements sur un cluster partagé** : les applications de production *doivent* tourner sur les nœuds `environment=prod` (machines dimensionnées, supervisées, sous contrat de maintenance), et les applications de recette sur les nœuds `staging`. C'est exactement la logique de l'exercice.
- **Matériel spécialisé** : une base de données ou un serveur de fichiers *doit* être placé sur des nœuds `disk In (ssd, nvme)`, et un traitement de machine learning sur `gpu Exists`.
- **Haute disponibilité géographique** : on *préfère* la zone ou le datacenter principal (`topology.kubernetes.io/zone=paris-1`) tout en autorisant la bascule vers le site de secours (`paris-2`) en cas de panne du premier, ce qui sert directement un PRA.
- **Contraintes réglementaires ou de licence** : les données de santé *doivent* rester sur les nœuds hébergés en France, ou un logiciel est licencié par serveur physique.

Le cas de Partie 9 en est une application directe : le serveur de fichiers doit tourner sur le nœud labellisé `role=storage`.

## Partie 9 : Défi intégration – Le portail intranet

### Architecture et choix techniques

Toute l'application est déployée dans le namespace `intranet`, **uniquement par des manifests YAML** (dossier `tp2/intranet/`, appliqué par `kubectl apply -f tp2/intranet/`). Tous les objets portent le label commun `app: intranet`, et un label `component` (`portal`, `api`, `files`) les distingue. Les sélecteurs des Services et des Deployments utilisent les **deux** labels, pour qu'un Service ne cible que son composant.

| Composant | Objets | Mise en œuvre |
|---|---|---|
| **portal** | ConfigMap `portal-nginx`, Deployment (2 replicas, `nginx:1.27`), Service **NodePort 30080** | Un init container `busybox:1.36` génère `index.html` dans un `emptyDir`, avec le nom, l'IP et le nœud du Pod (via la Downward API). nginx sert la page et fait **reverse proxy** de `/api/` vers `http://api` et de `/files/` vers `http://files` (configuration fournie par le ConfigMap). |
| **api** | Deployment (3 replicas, `traefik/whoami`), Service ClusterIP | requests 50m/32Mi, limits 100m/64Mi, readinessProbe HTTP, **RollingUpdate `maxSurge: 1` / `maxUnavailable: 0`**, et un hook **`preStop: sleep 5`**. |
| **files** | PV `pv-intranet-files` (1Gi, hostPath, Retain), PVC `pvc-files` (500Mi), Deployment (1 replica, `nginx:1.27`, stratégie Recreate), Service ClusterIP | `nodeSelector: role=storage`. Le PV a une `nodeAffinity role=storage`, et la PVC le désigne explicitement (`volumeName`). |

Préparation du cluster :

```
PS> kubectl get svc -A --field-selector spec.type=NodePort
NAMESPACE   NAME     TYPE       CLUSTER-IP       EXTERNAL-IP   PORT(S)        AGE
tp2         portal   NodePort   10.111.229.190   <none>        80:30080/TCP   57m
PS> kubectl delete -f tp2/08-portal-nodeport.yaml
deployment.apps "portal" deleted from tp2 namespace
service "portal" deleted from tp2 namespace
PS> kubectl label node tp2-m02 role=storage
node/tp2-m02 labeled
PS> kubectl get nodes -L role
NAME      STATUS   ROLES           AGE     VERSION   ROLE
tp2       Ready    control-plane   5h37m   v1.37.0
tp2-m02   Ready    <none>          5h37m   v1.37.0   storage
```

Le port 30080 était encore réservé par le Service `portal` de l'exercice 5.5. Un NodePort est **unique à l'échelle du cluster**, puisqu'il est ouvert sur tous les nœuds, quel que soit le namespace. Il faut donc le libérer avant de créer le portail intranet.

Deux choix méritent une explication :

- **`preStop: sleep 5` sur l'API** : lors d'un rolling update, la suppression d'un Pod déclenche **en parallèle** l'arrêt du container (SIGTERM) et le retrait du Pod des endpoints, puis la mise à jour des règles iptables par kube-proxy sur chaque nœud. Sans précaution, le container peut s'arrêter avant que tous les nœuds aient retiré ses règles, et quelques requêtes partent alors vers un Pod déjà arrêté (`Connection refused`). La pause de 5 s avant SIGTERM laisse le temps à la propagation : c'est la pratique standard du *graceful shutdown*. L'image `whoami` étant construite `FROM scratch` (sans shell ni `sleep`), on utilise l'action native `sleep` du hook plutôt qu'un `exec`.
- **Reverse proxy dans le portail** : il matérialise les communications portal → api et portal → files par leur **nom DNS court**. nginx résout `api` et `files` via le domaine de recherche `intranet.svc.cluster.local`. Le navigateur n'accède qu'au portail, et les deux autres services restent internes (ClusterIP).

### Manifests

**`tp2/intranet/00-namespace.yaml`**

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: intranet
  labels:
    app: intranet
```

**`tp2/intranet/01-api.yaml`** (état final)

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: intranet
  labels:
    app: intranet
    component: api
  annotations:
    kubernetes.io/change-cause: "Rollback vers traefik/whoami:v1.11"
spec:
  replicas: 3
  selector:
    matchLabels:
      app: intranet
      component: api
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  template:
    metadata:
      labels:
        app: intranet
        component: api
    spec:
      terminationGracePeriodSeconds: 30
      containers:
      - name: whoami
        image: traefik/whoami:v1.11
        ports:
        - name: http
          containerPort: 80
        resources:
          requests:
            cpu: 50m
            memory: 32Mi
          limits:
            cpu: 100m
            memory: 64Mi
        readinessProbe:
          httpGet:
            path: /
            port: http
          initialDelaySeconds: 2
          periodSeconds: 3
        lifecycle:
          preStop:
            sleep:
              seconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: api
  namespace: intranet
  labels:
    app: intranet
    component: api
spec:
  type: ClusterIP
  selector:
    app: intranet
    component: api
  ports:
  - name: http
    port: 80
    targetPort: http
```

**`tp2/intranet/02-files-storage.yaml`**

```yaml
apiVersion: v1
kind: PersistentVolume
metadata:
  name: pv-intranet-files
  labels:
    app: intranet
    component: files
spec:
  capacity:
    storage: 1Gi
  accessModes:
  - ReadWriteOnce
  persistentVolumeReclaimPolicy: Retain
  storageClassName: manual
  hostPath:
    path: /tmp/intranet-files
    type: DirectoryOrCreate
  nodeAffinity:
    required:
      nodeSelectorTerms:
      - matchExpressions:
        - key: role
          operator: In
          values: ["storage"]
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: pvc-files
  namespace: intranet
  labels:
    app: intranet
    component: files
spec:
  accessModes:
  - ReadWriteOnce
  storageClassName: manual
  volumeName: pv-intranet-files
  resources:
    requests:
      storage: 500Mi
```

**`tp2/intranet/03-files.yaml`**

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: files
  namespace: intranet
  labels:
    app: intranet
    component: files
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: intranet
      component: files
  template:
    metadata:
      labels:
        app: intranet
        component: files
    spec:
      nodeSelector:
        role: storage
      containers:
      - name: nginx
        image: nginx:1.27
        ports:
        - name: http
          containerPort: 80
        resources:
          requests:
            cpu: 50m
            memory: 32Mi
          limits:
            cpu: 200m
            memory: 128Mi
        readinessProbe:
          tcpSocket:
            port: http
          periodSeconds: 5
        volumeMounts:
        - name: documents
          mountPath: /usr/share/nginx/html
      volumes:
      - name: documents
        persistentVolumeClaim:
          claimName: pvc-files
---
apiVersion: v1
kind: Service
metadata:
  name: files
  namespace: intranet
  labels:
    app: intranet
    component: files
spec:
  type: ClusterIP
  selector:
    app: intranet
    component: files
  ports:
  - name: http
    port: 80
    targetPort: http
```

**`tp2/intranet/04-portal.yaml`**

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: portal-nginx
  namespace: intranet
  labels:
    app: intranet
    component: portal
data:
  default.conf: |
    server {
        listen 80;
        location / {
            root  /usr/share/nginx/html;
            index index.html;
        }
        location /api/ {
            proxy_pass http://api/;
        }
        location /files/ {
            proxy_pass http://files/;
        }
    }
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: portal
  namespace: intranet
  labels:
    app: intranet
    component: portal
spec:
  replicas: 2
  selector:
    matchLabels:
      app: intranet
      component: portal
  template:
    metadata:
      labels:
        app: intranet
        component: portal
    spec:
      volumes:
      - name: html
        emptyDir: {}
      - name: nginx-conf
        configMap:
          name: portal-nginx
      initContainers:
      - name: generate-home
        image: busybox:1.36
        env:
        - name: POD_NAME
          valueFrom:
            fieldRef:
              fieldPath: metadata.name
        - name: POD_IP
          valueFrom:
            fieldRef:
              fieldPath: status.podIP
        - name: NODE_NAME
          valueFrom:
            fieldRef:
              fieldPath: spec.nodeName
        command:
        - sh
        - -c
        - |
          cat > /work/index.html <<EOF
          <!DOCTYPE html>
          <html lang="fr">
          <head><meta charset="utf-8"><title>Portail intranet</title></head>
          <body style="font-family: sans-serif; max-width: 640px; margin: 40px auto;">
            <h1>Bienvenue sur le portail intranet</h1>
            <p>Page generee par l'init container le $(date '+%d/%m/%Y a %H:%M:%S').</p>
            <ul>
              <li>Pod : <b>${POD_NAME}</b></li>
              <li>IP du Pod : <b>${POD_IP}</b></li>
              <li>Noeud : <b>${NODE_NAME}</b></li>
            </ul>
            <h2>Services</h2>
            <ul>
              <li><a href="/api/">API interne</a> (whoami)</li>
              <li><a href="/files/pra.txt">Procedure PRA</a> (serveur de fichiers)</li>
            </ul>
          </body>
          </html>
          EOF
        volumeMounts:
        - name: html
          mountPath: /work
      containers:
      - name: nginx
        image: nginx:1.27
        ports:
        - name: http
          containerPort: 80
        resources:
          requests:
            cpu: 50m
            memory: 32Mi
          limits:
            cpu: 200m
            memory: 128Mi
        readinessProbe:
          httpGet:
            path: /
            port: http
          periodSeconds: 5
        volumeMounts:
        - name: html
          mountPath: /usr/share/nginx/html
        - name: nginx-conf
          mountPath: /etc/nginx/conf.d
---
apiVersion: v1
kind: Service
metadata:
  name: portal
  namespace: intranet
  labels:
    app: intranet
    component: portal
spec:
  type: NodePort
  selector:
    app: intranet
    component: portal
  ports:
  - name: http
    port: 80
    targetPort: http
    nodePort: 30080
```

**`tp2/intranet/99-client-test.yaml`** : un Pod outil `client` (`busybox:1.36`, label `role: test-client`, **sans** `app: intranet`, car il ne fait pas partie de l'application), qui exécute la boucle d'appels `tp2/intranet/loop-api.sh` :

```sh
#!/bin/sh
N=${1:-300}
i=1
while [ "$i" -le "$N" ]; do
  r=$(wget -qO- -T 2 http://api 2>/dev/null | grep Hostname)
  if [ -n "$r" ]; then
    echo "$(date +%T) #$i OK  $r"
  else
    echo "$(date +%T) #$i ERREUR"
  fi
  i=$((i+1))
  sleep 0.2
done
```

### Déploiement

```
PS> kubectl apply -f tp2/intranet/00-namespace.yaml
namespace/intranet created
PS> kubectl apply --dry-run=server -f tp2/intranet/       # validation préalable par l'API Server
[...] created (server dry run)
PS> kubectl apply -f tp2/intranet/
namespace/intranet unchanged
deployment.apps/api created
service/api created
persistentvolume/pv-intranet-files created
persistentvolumeclaim/pvc-files created
deployment.apps/files created
service/files created
configmap/portal-nginx created
deployment.apps/portal created
service/portal created
pod/client created

PS> kubectl get pv pv-intranet-files
NAME                CAPACITY   ACCESS MODES   RECLAIM POLICY   STATUS   CLAIM                STORAGECLASS   AGE
pv-intranet-files   1Gi        RWO            Retain           Bound    intranet/pvc-files   manual         5s

PS> kubectl -n intranet get deploy,svc,endpointslices -l app=intranet -o wide
NAME                     READY   UP-TO-DATE   AVAILABLE   AGE   CONTAINERS   IMAGES                 SELECTOR
deployment.apps/api      3/3     3            3           6s    whoami       traefik/whoami:v1.10   app=intranet,component=api
deployment.apps/files    1/1     1            1           6s    nginx        nginx:1.27             app=intranet,component=files
deployment.apps/portal   2/2     2            2           6s    nginx        nginx:1.27             app=intranet,component=portal

NAME             TYPE        CLUSTER-IP      EXTERNAL-IP   PORT(S)        AGE   SELECTOR
service/api      ClusterIP   10.99.238.96    <none>        80/TCP         6s    app=intranet,component=api
service/files    ClusterIP   10.111.79.3     <none>        80/TCP         6s    app=intranet,component=files
service/portal   NodePort    10.103.42.134   <none>        80:30080/TCP   6s    app=intranet,component=portal

NAME                                          ADDRESSTYPE   PORTS   ENDPOINTS
endpointslice.discovery.k8s.io/api-hld5s      IPv4          80      10.244.1.41,10.244.0.23,10.244.0.22
endpointslice.discovery.k8s.io/files-8p4kr    IPv4          80      10.244.1.42
endpointslice.discovery.k8s.io/portal-x9jjh   IPv4          80      10.244.1.43,10.244.0.24
```

### Validation

**1. Tous les composants `app=intranet` sont `Running` / `Ready`** (état final, après les mises à jour des points 4 et 8) :

```
PS> kubectl -n intranet get pods -l app=intranet -o wide -L component
NAME                      READY   STATUS    RESTARTS   AGE     IP            NODE      COMPONENT
api-55c46654b5-79zt4      1/1     Running   0          2m13s   10.244.0.26   tp2       api
api-55c46654b5-lxgqc      1/1     Running   0          2m9s    10.244.1.46   tp2-m02   api
api-55c46654b5-xgbmc      1/1     Running   0          2m18s   10.244.1.45   tp2-m02   api
files-677756ffb4-s6tpc    1/1     Running   0          2m52s   10.244.1.44   tp2-m02   files
portal-8655ddbdfb-78j2s   1/1     Running   0          3m19s   10.244.0.24   tp2       portal
portal-8655ddbdfb-f4jf4   1/1     Running   0          3m19s   10.244.1.43   tp2-m02   portal

PS> kubectl get pods -A -l app=intranet --field-selector=status.phase!=Running
No resources found
```

**2. Le portail est accessible depuis le navigateur via le NodePort**

```
PS> minikube service portal -p tp2 -n intranet --url
http://127.0.0.1:61998
PS> curl.exe -s http://127.0.0.1:61998 | Select-String "h1|Pod :|IP du Pod|Noeud"
  <h1>Bienvenue sur le portail intranet</h1>
    <li>Pod : <b>portal-8655ddbdfb-78j2s</b></li>
    <li>IP du Pod : <b>10.244.0.24</b></li>
    <li>Noeud : <b>tp2</b></li>
PS> curl.exe -s http://127.0.0.1:61998/files/pra.txt
Procedure PRA v1
PS> curl.exe -s http://127.0.0.1:61998/api/ | Select-String "Hostname"
Hostname: api-55c46654b5-xgbmc
```

Le tunnel `minikube service` relie `127.0.0.1:61998` sur Windows au NodePort 30080 des nœuds (voir 5.5). La page d'accueil générée par l'init container s'affiche, et les liens `/api/` et `/files/` traversent le portail jusqu'aux services internes.

![Portail intranet dans le navigateur](captures/9-navigateur-portail.png)

Dans le navigateur, c'est l'autre replica qui a répondu : `portal-8655ddbdfb-f4jf4`, d'IP `10.244.1.43`, sur le nœud `tp2-m02`. Avec `curl`, c'était `78j2s` sur `tp2`. Le Service NodePort répartit donc bien les connexions entre les deux Pods du portail, et chacun affiche sa propre identité, générée par son init container.

**3. Depuis un Pod `portal`, `api` et `files` sont joignables par leur nom DNS, et `files/pra.txt` renvoie le document**

```
PS> kubectl -n intranet exec deploy/files -- sh -c "echo 'Procedure PRA v1' > /usr/share/nginx/html/pra.txt; ls -l /usr/share/nginx/html"
-rw-r--r-- 1 root root 17 Dec  4 15:10 pra.txt

PS> kubectl -n intranet exec deploy/portal -c nginx -- getent hosts api files portal
10.99.238.96    api.intranet.svc.cluster.local
10.111.79.3     files.intranet.svc.cluster.local
10.103.42.134   portal.intranet.svc.cluster.local

PS> kubectl -n intranet exec deploy/portal -c nginx -- curl -s http://api | Select-String "Hostname|IP: 10"
Hostname: api-6d7b5f4d98-cmcn5
IP: 10.244.1.41

PS> kubectl -n intranet exec deploy/portal -c nginx -- curl -s http://files/pra.txt
Procedure PRA v1

PS> kubectl -n intranet exec deploy/portal -c nginx -- curl -s http://api.intranet.svc.cluster.local | Select-String "Hostname"
Hostname: api-6d7b5f4d98-cmcn5
PS> kubectl -n intranet exec deploy/portal -c nginx -- curl -s http://files.intranet.svc.cluster.local/pra.txt
Procedure PRA v1

PS> kubectl -n intranet exec deploy/portal -c nginx -- curl -s http://localhost/files/pra.txt     # via le reverse proxy
Procedure PRA v1
```

Les noms courts `api` et `files` sont résolus par CoreDNS en ClusterIP du **même namespace**, grâce au domaine de recherche `intranet.svc.cluster.local`.

**4. Zéro downtime pendant une mise à jour d'image de l'API (v1.10 → v1.11)**

La boucle d'appels tourne dans le Pod `client` (250 appels, un toutes les 0,2 s environ). Pendant ce temps, l'image est modifiée dans `01-api.yaml` (`traefik/whoami:v1.11`, avec un `change-cause` adapté) et le fichier est réappliqué.

```
PS> kubectl -n intranet exec client -- sh /tmp/loop-api.sh 250      # en arrière-plan
PS> kubectl apply -f tp2/intranet/01-api.yaml
deployment.apps/api configured
service/api unchanged
PS> kubectl -n intranet rollout status deployment/api
Waiting for deployment "api" rollout to finish: 1 out of 3 new replicas have been updated...
Waiting for deployment "api" rollout to finish: 2 out of 3 new replicas have been updated...
Waiting for deployment "api" rollout to finish: 1 old replicas are pending termination...
deployment "api" successfully rolled out
PS> kubectl -n intranet get rs -l component=api
NAME             DESIRED   CURRENT   READY   AGE
api-55c46654b5   3         3         3       46s
api-6d7b5f4d98   0         0         0       107s
PS> kubectl -n intranet rollout history deployment/api
REVISION  CHANGE-CAUSE
1         Deploiement initial traefik/whoami:v1.10
2         Mise a jour vers traefik/whoami:v1.11
```

Extraits de la sortie de la boucle :

```
15:11:17 #1 OK  Hostname: api-6d7b5f4d98-cmcn5       ← v1.10 uniquement
15:11:18 #3 OK  Hostname: api-6d7b5f4d98-kvqhc
...
15:11:28 #54 OK  Hostname: api-6d7b5f4d98-m2cg4
15:11:28 #55 OK  Hostname: api-55c46654b5-xgbmc      ← 1er Pod v1.11 prêt : les deux versions répondent
15:11:28 #56 OK  Hostname: api-6d7b5f4d98-cmcn5
...
15:11:36 #92 OK  Hostname: api-6d7b5f4d98-m2cg4      ← dernière réponse d'un Pod v1.10
15:11:36 #93 OK  Hostname: api-55c46654b5-lxgqc
...
15:12:08 #250 OK  Hostname: api-55c46654b5-lxgqc     ← v1.11 uniquement

=== Boucle : 250 appels, 0 erreur(s) ===
Count Name
   23 api-6d7b5f4d98-cmcn5
   20 api-6d7b5f4d98-kvqhc
   34 api-6d7b5f4d98-m2cg4
   74 api-55c46654b5-xgbmc
   53 api-55c46654b5-79zt4
   46 api-55c46654b5-lxgqc
```

**Aucune erreur sur 250 appels.** Pendant environ 8 s, les anciens et les nouveaux Pods ont répondu en même temps, puis seuls les Pods v1.11 ont répondu. Trois mécanismes y contribuent : `maxUnavailable: 0`, qui garde toujours 3 Pods prêts ; la readinessProbe, grâce à laquelle un nouveau Pod ne reçoit du trafic qu'une fois prêt ; et le `preStop: sleep 5`, grâce auquel un ancien Pod continue de répondre le temps que kube-proxy le retire des règles iptables.

**5. Persistance : un document déposé sur `files` survit à la suppression de son Pod**

```
PS> kubectl -n intranet exec deploy/files -- sh -c "echo 'Annuaire des astreintes - v1' > /usr/share/nginx/html/astreintes.txt"
PS> kubectl -n intranet delete pod files-677756ffb4-pqz4c
pod "files-677756ffb4-pqz4c" deleted from intranet namespace
PS> kubectl -n intranet rollout status deployment/files --timeout=90s
deployment "files" successfully rolled out
PS> kubectl -n intranet get pod -l component=files -o wide
NAME                     READY   STATUS    RESTARTS   AGE   IP            NODE
files-677756ffb4-s6tpc   1/1     Running   0          3s    10.244.1.44   tp2-m02
PS> kubectl -n intranet exec client -- wget -qO- http://files/astreintes.txt
Annuaire des astreintes - v1
PS> kubectl -n intranet exec client -- wget -qO- http://files/pra.txt
Procedure PRA v1
PS> minikube -p tp2 ssh -n tp2-m02 -- "ls -l /tmp/intranet-files"
-rw-r--r-- 1 root root 17 Dec  4 15:10 pra.txt
```

Le nouveau Pod (`s6tpc`, nouvelle IP) a remonté la même PVC, donc le même PV, et les deux documents sont toujours servis.

**6. Placement : le Pod `files` tourne sur le nœud `role=storage`**

```
PS> kubectl -n intranet get pod -l component=files -o "custom-columns=POD:.metadata.name,NOEUD:.spec.nodeName"
POD                      NOEUD
files-677756ffb4-pqz4c   tp2-m02
PS> kubectl get nodes -L role
NAME      STATUS   ROLES           AGE     VERSION   ROLE
tp2       Ready    control-plane   5h38m   v1.37.0
tp2-m02   Ready    <none>          5h38m   v1.37.0   storage
```

Le Pod est sur `tp2-m02`, seul nœud portant `role=storage`, avant **et** après sa recréation (point 5). Le placement est garanti deux fois : par le `nodeSelector` du Deployment et par la `nodeAffinity` du PV.

**8. Mise à jour volontairement ratée de l'API pendant la boucle, puis retour arrière**

L'image passe à `traefik/whoami:v9.99` dans `01-api.yaml`, et le fichier est appliqué alors que la boucle tourne (200 appels).

```
PS> kubectl apply -f tp2/intranet/01-api.yaml   (image v9.99)
deployment.apps/api configured
PS> kubectl -n intranet rollout status deployment/api --timeout=40s
Waiting for deployment "api" rollout to finish: 1 out of 3 new replicas have been updated...
error: timed out waiting for the condition
PS> kubectl -n intranet get deploy,rs,pods -l component=api
NAME                  READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/api   3/3     1            3           2m46s

NAME                             DESIRED   CURRENT   READY   AGE
replicaset.apps/api-55c46654b5   3         3         3       105s
replicaset.apps/api-6d7b5f4d98   0         0         0       2m46s
replicaset.apps/api-f6764dcfc    1         1         0       40s

NAME                       READY   STATUS         RESTARTS   AGE
pod/api-55c46654b5-79zt4   1/1     Running        0          100s
pod/api-55c46654b5-lxgqc   1/1     Running        0          96s
pod/api-55c46654b5-xgbmc   1/1     Running        0          105s
pod/api-f6764dcfc-jsfjj    0/1     ErrImagePull   0          40s
PS> kubectl -n intranet get events --field-selector involvedObject.name=api-f6764dcfc-jsfjj
Warning   Failed    pod/api-f6764dcfc-jsfjj   Failed to pull image "traefik/whoami:v9.99": [...] docker.io/traefik/whoami:v9.99: not found
Warning   Failed    pod/api-f6764dcfc-jsfjj   Error: ImagePullBackOff

=== Boucle pendant la mise à jour ratée : 200 appels, 0 erreur(s) ===
Count Name
   55 api-55c46654b5-xgbmc
   87 api-55c46654b5-lxgqc
   58 api-55c46654b5-79zt4
```

Le Pod v9.99 n'est jamais prêt, donc il ne reçoit aucun trafic, et `maxUnavailable: 0` interdit de supprimer les Pods v1.11. La boucle ne voit **aucune erreur** : seuls les 3 Pods v1.11 répondent.

**Retour arrière** : comme on le ferait avec un `git revert`, le fichier est remis en `traefik/whoami:v1.11` (avec le `change-cause` « Rollback vers traefik/whoami:v1.11 ») puis réappliqué, la boucle tournant toujours.

```
PS> kubectl apply -f tp2/intranet/01-api.yaml   (retour à v1.11)
deployment.apps/api configured
PS> kubectl -n intranet rollout status deployment/api
deployment "api" successfully rolled out
PS> kubectl -n intranet get rs,pods -l component=api
NAME                             DESIRED   CURRENT   READY   AGE
replicaset.apps/api-55c46654b5   3         3         3       2m18s
replicaset.apps/api-6d7b5f4d98   0         0         0       3m19s
replicaset.apps/api-f6764dcfc    0         0         0       73s

NAME                       READY   STATUS    RESTARTS   AGE
pod/api-55c46654b5-79zt4   1/1     Running   0          2m13s
pod/api-55c46654b5-lxgqc   1/1     Running   0          2m9s
pod/api-55c46654b5-xgbmc   1/1     Running   0          2m18s
PS> kubectl -n intranet rollout history deployment/api
REVISION  CHANGE-CAUSE
1         Deploiement initial traefik/whoami:v1.10
3         Mise a jour ratee vers traefik/whoami:v9.99
4         Rollback vers traefik/whoami:v1.11

=== Boucle pendant le retour arrière : 80 appels, 0 erreur(s) ===
```

Le template revenant à l'identique de la révision 2, le Deployment réutilise **son ReplicaSet existant** (`api-55c46654b5`, toujours à 3 Pods). Le retour arrière est donc instantané : le ReplicaSet v9.99 passe à 0 et le Pod en échec disparaît. La révision 2 devient la révision 4, et le fichier versionné reste la source de vérité. **Total sur les points 4 et 8 : 530 appels, 0 erreur.**

### Schéma réseau (point 7)

Le schéma est fourni au format draw.io (`schema-reseau-intranet.drawio`), et son export est inséré ci-dessous :

![Schéma réseau du portail intranet](captures/9-schema-reseau.png)

Version texte :

```
Navigateur ──► Service portal ──► Pods portal ×2 ──/api/───► Service api ───► Pods api ×3
(127.0.0.1)     NodePort 30080     (nginx proxy)  ──/files/─► Service files ─► Pod files (tp2-m02)
                                                                                     │
                                                               PVC pvc-files ⇄ PV pv-intranet-files
```

**Chemin d'une requête navigateur** (par exemple `http://127.0.0.1:61998/files/pra.txt`) :

1. Le navigateur envoie la requête à `127.0.0.1:61998` sur Windows. Le tunnel `minikube service` la transfère vers le NodePort `30080` d'un nœud (par exemple `192.168.58.2`).
2. Sur ce nœud, netfilter fait passer le paquet par `KUBE-NODEPORTS` (`dport 30080`) → `KUBE-EXT` (marque pour SNAT) → `KUBE-SVC` du Service `portal` → tirage `1/2` → `KUBE-SEP` → **DNAT** vers un Pod portal, par exemple `10.244.1.43:80` sur `tp2-m02`.
3. Si le Pod est sur l'autre nœud, le paquet est routé via `192.168.58.3` (route podCIDR du CNI), puis par la paire veth jusqu'à l'`eth0` du Pod. Le **MASQUERADE** (SNAT vers l'IP du nœud d'entrée) garantit que la réponse revient par le même chemin.
4. nginx (portal) reçoit `/files/pra.txt`. Le reverse proxy résout `files` via CoreDNS (`10.96.0.10`) en `10.111.79.3`, puis ouvre une connexion vers ce Service. Les règles iptables du nœud du portail font un **DNAT** vers le Pod `files` (`10.244.1.44`, sur `tp2-m02`).
5. nginx (files) lit `pra.txt` dans `/usr/share/nginx/html`, c'est-à-dire la PVC `pvc-files`, donc le PV `pv-intranet-files`, donc `/tmp/intranet-files` sur `tp2-m02`. La réponse remonte la chaîne en sens inverse (dé-NAT par conntrack à chaque étape).

## Questions de révision

**1. Pod vs Deployment : pourquoi ne jamais déployer de Pod « à nu » en production ?**
Un Pod seul n'est surveillé par personne. S'il plante ou si son nœud tombe il n'est pas recréé (comme `ghost` en 8.1). Le Deployment apporte l'auto-réparation et le scaling ainsi que les mises à jour sans coupure.

**2. ReplicaSet vs Deployment : quelle fonctionnalité le Deployment ajoute-t-il ?**
Le ReplicaSet maintient juste N Pods. Le Deployment gère en plus les versions avec le rolling update et l'historique ainsi que le rollback (`rollout undo`).

**3. Labels : comment un Service et un ReplicaSet retrouvent-ils « leurs » Pods ?**
Ils n'utilisent ni nom ni IP mais uniquement leur sélecteur de labels. Tout Pod qui porte les bons labels est compté par le ReplicaSet et ajouté aux endpoints du Service s'il est prêt (vu en 3.2).

**4. Services : tableau comparatif ClusterIP / NodePort / LoadBalancer**

| Type | Accès | Usage |
|---|---|---|
| ClusterIP | interne au cluster uniquement | communication entre composants (`api` et `files`) |
| NodePort | IP d'un nœud + port 30000–32767 | tests et exposition simple (`portal` sur 30080) |
| LoadBalancer | IP externe fournie par le cloud | exposition en production |

**5. Réseau : trajet d'un paquet entre un Pod client et un Pod derrière un Service ClusterIP**
Le client résout le nom du Service en ClusterIP grâce à CoreDNS. Les règles iptables de kube-proxy font ensuite un DNAT vers l'IP d'un Pod choisi au hasard puis le CNI route le paquet jusqu'à ce Pod.

**6. Volumes : classez emptyDir, hostPath et PV/PVC selon leur durée de vie**
emptyDir < hostPath < PV/PVC. Un emptyDir disparaît avec le Pod et un hostPath reste lié au nœud. Un PV/PVC est indépendant des Pods donc les données survivent (vu avec `files`).

**7. Scheduling : nodeName, nodeSelector, nodeAffinity : avantages et limites de chacun**
- `nodeName` est simple et direct mais il contourne le Scheduler (aucune vérification et Pod perdu si le nœud n'existe pas).
- `nodeSelector` est simple mais ne fait que des égalités strictes (Pod en Pending si aucun nœud ne correspond).
- `nodeAffinity` est le plus souple avec des opérateurs et des règles obligatoires ou préférées mais il est plus verbeux.

**8. Architecture : décrivez le chemin complet de l'application d'un manifest de Deployment jusqu'au démarrage du container**
`kubectl apply` envoie le manifest à l'API Server qui le stocke dans etcd. Le contrôleur Deployment crée un ReplicaSet qui crée les Pods. Le Scheduler choisit un nœud puis le kubelet de ce nœud demande au runtime de lancer le container et le CNI lui donne une IP.

## Nettoyage
