# TP2 – Partie 1 : Pods, Deployments, Services, Volumes et Scheduling
**Auteur :** JACQUES Paul-André
**Formation :** Mastère Systèmes, Réseaux et Cloud Computing
**Date :** 04/12/2026
**Dépôt Git (manifests YAML) :** https://github.com/paulandre51/tp2-kubernetes

## Partie 0 : Préparation du cluster

### Exercice 0.1 – Cluster multi-nœuds

```powershell
minikube start -p tp2 --nodes 2 --driver=docker --cpus=2 --memory=2200
```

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

```powershell
kubectl get nodes -o wide
```

```
NAME      STATUS   ROLES           AGE   VERSION   INTERNAL-IP    OS-IMAGE                         KERNEL-VERSION                               CONTAINER-RUNTIME
tp2       Ready    control-plane   21m   v1.37.0   192.168.58.2   Debian GNU/Linux 12 (bookworm)   5.15.167.4-microsoft-standard-WSL2 (amd64)   containerd://2.3.4
tp2-m02   Ready    <none>          21m   v1.37.0   192.168.58.3   Debian GNU/Linux 12 (bookworm)   5.15.167.4-microsoft-standard-WSL2 (amd64)   containerd://2.3.4
```

```powershell
kubectl get nodes -o "custom-columns=NOM:.metadata.name,PODCIDR:.spec.podCIDR,IP:.status.addresses[0].address"
```

```
NOM       PODCIDR         IP
tp2       10.244.0.0/24   192.168.58.2
tp2-m02   10.244.1.0/24   192.168.58.3
```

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

### Exercice 0.2 – Namespace de travail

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

## Partie 1 : Impératif vs Déclaratif

### Exercice 1.1 – Générer un manifest

```powershell
kubectl run web --image=nginx:1.27 --dry-run=client -o yaml | Out-File -Encoding utf8 tp2/01-pod-web.yaml
kubectl create deployment web-deploy --image=nginx:1.27 --replicas=3 --dry-run=client -o yaml | Out-File -Encoding utf8 tp2/01-deploy-web.yaml
```

### Exercice 1.2 – Impératif vs déclaratif sur un même fichier

```
PS> kubectl create -f tp2/01-pod-web.yaml
pod/web created
PS> kubectl create -f tp2/01-pod-web.yaml
Error from server (AlreadyExists): error when creating "tp2/01-pod-web.yaml": pods "web" already exists
```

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

```
PS> kubectl apply -f tp2/01-pod-web.yaml
pod/web configured
PS> kubectl get pod web --show-labels
NAME   READY   STATUS    RESTARTS   AGE     LABELS
web    1/1     Running   0          2m29s   run=web,version=1.27
```

## Partie 2 : Pods avancés

### Exercice 2.1 – Pod multi-containers et namespace réseau partagé

```
PS> kubectl apply -f tp2/02-pod-sidecar.yaml
pod/web-sidecar created
PS> kubectl get pod web-sidecar -o wide
NAME          READY   STATUS    RESTARTS   AGE   IP           NODE
web-sidecar   2/2     Running   0          4s    10.244.1.4   tp2-m02
```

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

### Exercice 2.2 – Init container

```yaml
    command: ["sh", "-c", "echo 'Erreur : dependance injoignable' && exit 1"]
```

```
PS> kubectl get pods -w
NAME          READY   STATUS            RESTARTS   AGE
web-init      0/1     Pending           0          0s
web-init      0/1     Init:0/1          0          0s
web-init      0/1     PodInitializing   0          11s
web-init      1/1     Running           0          11s
```

```
PS> kubectl apply -f tp2/03-pod-init.yaml
pod/web-init created
PS> kubectl exec web-init -c web -- curl -s localhost
Bienvenue sur l'intranet
```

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

## Partie 3 : Labels, sélecteurs et ReplicaSet

### Exercice 3.1 – Jouer avec les labels

```powershell
kubectl run pod-a --image=nginx:1.27 --labels="app=portal,env=dev,tier=frontend"
kubectl run pod-b --image=nginx:1.27 --labels="app=portal,env=prod,tier=frontend"
kubectl run pod-c --image=nginx:1.27 --labels="app=portal,env=prod,tier=backend"
kubectl run pod-d --image=nginx:1.27 --labels="app=monitoring,env=qa,tier=frontend"
```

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

```
PS> kubectl delete pods -l "app in (portal,monitoring)"
pod "pod-a" deleted from tp2 namespace
pod "pod-b" deleted from tp2 namespace
pod "pod-c" deleted from tp2 namespace
pod "pod-d" deleted from tp2 namespace
```

### Exercice 3.2 – ReplicaSet et self-healing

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

```
PS> kubectl delete pod portal-rs-ghtkn --wait=false
pod "portal-rs-ghtkn" deleted from tp2 namespace
PS> kubectl get pods -l app=portal-rs
NAME              READY   STATUS    RESTARTS   AGE
portal-rs-48hmz   1/1     Running   0          2s
portal-rs-sb6fb   1/1     Running   0          3s
portal-rs-zh8cg   1/1     Running   0          3s
```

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

```
PS> kubectl get events --field-selector involvedObject.name=portal-rs --sort-by=.lastTimestamp
LAST SEEN   TYPE     REASON             OBJECT                 MESSAGE
25s         Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-ghtkn
25s         Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-zh8cg
25s         Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-sb6fb
24s         Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-48hmz
15s         Normal   SuccessfulDelete   replicaset/portal-rs   Deleted pod: intrus
4s          Normal   SuccessfulCreate   replicaset/portal-rs   Created pod: portal-rs-j68b4
```

```
PS> kubectl delete rs portal-rs
replicaset.apps "portal-rs" deleted from tp2 namespace
PS> kubectl delete pod portal-rs-48hmz
pod "portal-rs-48hmz" deleted from tp2 namespace
```

## Partie 4 : Deployments, Rolling Update et Rollback

### Exercice 4.1 – Deployment de l'API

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

```
Ancien RS : 4  4  3  3  2  2  1  1  0
Nouveau RS: 0  1  1  2  2  3  3  4  4
Total     : 4  5  4  5  4  5  4  5  4     (jamais < 4 Ready, jamais > 5)
            ↑ crée 1 nouveau → attend Ready (readinessProbe) → supprime 1 ancien → ...
```

### Exercice 4.2 – Rolling update

```powershell
# Terminal 2
kubectl get pods -l app=api -w
# Terminal 1
kubectl apply -f tp2/05-deploy-api.yaml
kubectl rollout status deployment/api
kubectl get rs -l app=api
kubectl rollout history deployment/api
```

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

```
PS> kubectl get pods -l app=api -w
NAME                   READY   STATUS              RESTARTS   AGE
api-f577dbf86-b6m48    1/1     Running             0          7m
api-f577dbf86-cbkk4    1/1     Running             0          7m
api-f577dbf86-lxkg6    1/1     Running             0          7m
api-f577dbf86-qsnch    1/1     Running             0          7m
api-5bbc8bd6c5-nt7k9   0/1     Pending             0          0s
api-5bbc8bd6c5-nt7k9   0/1     ContainerCreating   0          0s
api-5bbc8bd6c5-nt7k9   0/1     Running             0          3s
api-5bbc8bd6c5-nt7k9   1/1     Running             0          9s
api-f577dbf86-lxkg6    1/1     Terminating         0          7m21s
api-5bbc8bd6c5-b2l5j   0/1     Pending             0          0s
api-f577dbf86-lxkg6    0/1     Error               0          7m21s
api-5bbc8bd6c5-b2l5j   1/1     Running             0          9s
api-f577dbf86-qsnch    1/1     Terminating         0          7m30s
api-5bbc8bd6c5-jvp7g   0/1     Pending             0          0s
api-5bbc8bd6c5-jvp7g   1/1     Running             0          6s
api-f577dbf86-b6m48    1/1     Terminating         0          7m36s
api-5bbc8bd6c5-2h5sz   0/1     Pending             0          0s
api-5bbc8bd6c5-2h5sz   1/1     Running             0          6s
api-f577dbf86-cbkk4    1/1     Terminating         0          7m42s
api-f577dbf86-cbkk4    0/1     Error               0          7m42s
```

### Exercice 4.3 – Mise à jour ratée et rollback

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

```
PS> kubectl apply -f tp2/05-deploy-api.yaml
deployment.apps/api unchanged
PS> kubectl rollout history deployment/api
REVISION  CHANGE-CAUSE
1         Deploiement initial traefik/whoami:v1.10
3         Mise a jour ratee vers traefik/whoami:v9.99
4         Mise a jour vers traefik/whoami:v1.11
```

### Exercice 4.4 – Recreate vs RollingUpdate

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

## Partie 5 : Services et réseau

### Exercice 5.1 – Service ClusterIP et load balancing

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

### Exercice 5.3 – Sous le capot : kube-proxy et iptables

#### 1. Ping de l'IP du Service, puis de l'IP d'un Pod (depuis le Pod `test`, sur `tp2-m02`)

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

```
PS> minikube -p tp2 ssh -- "ip -4 addr show | grep -c 10.106.99.55"
0
```

#### 2. Règles NAT créées par kube-proxy pour le Service `api` (6 replicas)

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

#### 3. Chaînes et probabilités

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

### Exercice 5.4 – Casser le sélecteur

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

```
PS> kubectl apply -f tp2/07-svc-api.yaml
service/api configured
PS> kubectl get endpointslices -l kubernetes.io/service-name=api
NAME        ADDRESSTYPE   PORTS   ENDPOINTS                                        AGE
api-xx8gg   IPv4          80      10.244.1.25,10.244.1.26,10.244.0.8 + 1 more...   112s
PS> kubectl exec test -- sh -c "wget -qO- -T 3 api | head -1"
Hostname: api-5bbc8bd6c5-2h5sz
```

### Exercice 5.5 – Portail exposé en NodePort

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

```
PS> curl.exe -s -m 5 -o NUL -w "HTTP %{http_code}" http://192.168.58.2:30080
HTTP 000

PS> minikube service portal -p tp2 -n tp2 --url
http://127.0.0.1:53215
! Comme vous utilisez un pilote Docker sur windows, le terminal doit être ouvert pour l'exécuter.
PS> curl.exe -s http://127.0.0.1:53215 | findstr title
<title>Welcome to nginx!</title>
```

![Portail via NodePort dans le navigateur](captures/5.5-navigateur-nodeport.png)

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

```
NœudIP:30080 ─► KUBE-NODEPORTS (dport 30080)
                  └─► KUBE-EXT-4BUG... ─► KUBE-MARK-MASQ (marque 0x4000)
                                        └─► KUBE-SVC-4BUG... ─ p=1/2 ─► DNAT 10.244.0.14:80 (Pod sur tp2)
                                                             └ reste ─► DNAT 10.244.1.27:80 (Pod sur tp2-m02)
               POSTROUTING ─► KUBE-POSTROUTING : marque 0x4000 → MASQUERADE (SNAT vers l'IP du nœud)
```

```
PS> kubectl apply -f portal-25000.yaml      # même Service, nodePort: 25000
The Service "portal-25000" is invalid: spec.ports[0].nodePort: Invalid value: 25000: provided port is not in the valid range. The range of valid ports is 30000-32767
```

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

## Partie 6 : Namespaces

### Exercice 6.1 – Environnements dev et prod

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
IP: 10.244.0.15

PS> kubectl exec -n dev test -- sh -c "wget -qO- api.prod | grep -E 'Hostname|IP: 10'"
Hostname: api-5bbc8bd6c5-4272b
IP: 10.244.1.29

PS> kubectl exec -n dev test -- sh -c "wget -qO- api.prod.svc.cluster.local | grep -E 'Hostname|IP: 10'"
Hostname: api-5bbc8bd6c5-4272b
IP: 10.244.1.29
```

### Exercice 6.3 – Suppression en cascade

```powershell
kubectl get all -n dev
kubectl get configmaps,serviceaccounts,endpointslices -n dev
kubectl delete namespace dev
kubectl get ns
kubectl get all -n dev
kubectl get all -n prod
```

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

## Partie 7 : Volumes et persistance

### Exercice 7.1 – emptyDir : éphémère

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

### Exercice 7.2 – hostPath : lié au nœud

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

### Exercice 7.3 – PersistentVolume et PersistentVolumeClaim : le serveur de fichiers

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

## Partie 8 : Scheduling

### Exercice 8.1 – nodeName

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

```
PS> kubectl get pods -l exercice=8.1 -o wide
NAME     READY   STATUS    RESTARTS   AGE   IP            NODE
pinned   1/1     Running   0          75s   10.244.1.35   tp2-m02
```

### Exercice 8.2 – nodeSelector

#### 1. et 2. Label `disk=ssd` sur le second nœud, puis Deployment `fast-app`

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

#### 3. Pod avec `nodeSelector: disk=nvme`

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

### Exercice 8.3 – Node Affinity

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

## Partie 9 : Défi intégration – Le portail intranet

### Architecture et choix techniques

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

#### 1. Tous les composants `app=intranet` sont `Running` / `Ready`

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

#### 2. Le portail est accessible depuis le navigateur via le NodePort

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

![Portail intranet dans le navigateur](captures/9-navigateur-portail.png)

#### 3. Depuis un Pod `portal`, `api` et `files` sont joignables par leur nom DNS, et `files/pra.txt` renvoie le document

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

#### 4. Zéro downtime pendant une mise à jour d'image de l'API (v1.10 → v1.11)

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

```
15:11:17 #1 OK  Hostname: api-6d7b5f4d98-cmcn5
15:11:18 #3 OK  Hostname: api-6d7b5f4d98-kvqhc
...
15:11:28 #54 OK  Hostname: api-6d7b5f4d98-m2cg4
15:11:28 #55 OK  Hostname: api-55c46654b5-xgbmc
15:11:28 #56 OK  Hostname: api-6d7b5f4d98-cmcn5
...
15:11:36 #92 OK  Hostname: api-6d7b5f4d98-m2cg4
15:11:36 #93 OK  Hostname: api-55c46654b5-lxgqc
...
15:12:08 #250 OK  Hostname: api-55c46654b5-lxgqc

=== Boucle : 250 appels, 0 erreur(s) ===
Count Name
   23 api-6d7b5f4d98-cmcn5
   20 api-6d7b5f4d98-kvqhc
   34 api-6d7b5f4d98-m2cg4
   74 api-55c46654b5-xgbmc
   53 api-55c46654b5-79zt4
   46 api-55c46654b5-lxgqc
```

#### 5. Persistance : un document déposé sur `files` survit à la suppression de son Pod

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

#### 6. Placement : le Pod `files` tourne sur le nœud `role=storage`

```
PS> kubectl -n intranet get pod -l component=files -o "custom-columns=POD:.metadata.name,NOEUD:.spec.nodeName"
POD                      NOEUD
files-677756ffb4-pqz4c   tp2-m02
PS> kubectl get nodes -L role
NAME      STATUS   ROLES           AGE     VERSION   ROLE
tp2       Ready    control-plane   5h38m   v1.37.0
tp2-m02   Ready    <none>          5h38m   v1.37.0   storage
```

#### 8. Mise à jour volontairement ratée de l'API pendant la boucle, puis retour arrière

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

### Schéma réseau (point 7)

![Schéma réseau du portail intranet](captures/9-schema-reseau.png)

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
