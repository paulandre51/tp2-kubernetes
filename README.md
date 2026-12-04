# TP2 Kubernetes – Partie 1 : Pods, Deployments, Services, Volumes et Scheduling

Manifests et rapport du TP2 (cluster Minikube à 2 nœuds, profil `tp2`).

| Chemin | Contenu |
|---|---|
| `tp2/` | Manifests des parties 0 à 8 (numérotés dans l'ordre du TP) |
| `tp2/intranet/` | Défi final « Portail intranet » (portal, api, files, PV/PVC) |
| `rapport-tp2.md` | Rapport : commandes, sorties, réponses aux questions |
| `schema-reseau-intranet.drawio` | Schéma réseau du défi (draw.io) |
| `captures/` | Captures navigateur et export du schéma |

Déploiement du défi :

```
kubectl label node tp2-m02 role=storage
kubectl apply -f tp2/intranet/
minikube service portal -p tp2 -n intranet --url
```
