#!/bin/sh
# Boucle d'appels continus a l'API (validation zero downtime, points 4 et 8 du defi)
# Usage : sh loop-api.sh <nombre d'appels>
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
