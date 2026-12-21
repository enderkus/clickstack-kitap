#!/usr/bin/env bash
# Bölüm 17: ClickHouse operatörünün oluşturduğu Secret'ı yedekler.
# Bu Secret, Keeper kimliğini ve iç parolaları taşır. ClickHouseCluster kaynağına bağlı olduğu için
# "helm uninstall" ile birlikte silinir. Diskler (PVC) kalsa bile, yeni kurulum yeni bir kimlik üretir
# ve ClickHouse eski Keeper verisine bağlanamaz. Kaldırmadan önce bu betiği çalıştırın.
# Kullanım: ./operator-secret-yedekle.sh [release-adı]   (varsayılan: clickstack)
set -euo pipefail
cd "$(dirname "$0")"
RELEASE="${1:-clickstack}"
AD="${RELEASE}-clickhouse-clickhouse"
DOSYA="operator-secret-${AD}.json"
touch "$DOSYA" && chmod 600 "$DOSYA"
# Sahiplik ve küme içi alanları çıkarıyoruz ki Secret, kaynak silinince yeniden silinmesin
kubectl get secret "$AD" -o json | python3 -c '
import sys, json
s = json.load(sys.stdin)
m = s["metadata"]
for k in ("ownerReferences", "uid", "resourceVersion", "creationTimestamp", "managedFields"):
    m.pop(k, None)
json.dump(s, sys.stdout, indent=2)
' > "$DOSYA"
echo "$DOSYA yazıldı. Geri yüklemek için: kubectl apply -f $DOSYA"
