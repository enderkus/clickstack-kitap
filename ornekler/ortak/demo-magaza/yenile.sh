#!/usr/bin/env bash
# Demo Mağaza verisini tazeler: eski demo verisini siler ve son 60 dakikaya yeniden üretir.
# Sonraki bölümlerdeki sayıların kitaptakilerle aynı çıkması için bunu kullanın.
set -euo pipefail
cd "$(dirname "$0")"
: "${CLICKSTACK_API_KEY:?Önce CLICKSTACK_API_KEY değişkenini ayarlayın.}"
SERVISLER="'magaza-web', 'katalog-api', 'sepet-api', 'odeme-api'"
for tablo in otel_traces otel_logs; do
  docker exec clickstack clickhouse-client --query "DELETE FROM $tablo WHERE ServiceName IN ($SERVISLER)"
done
echo "Eski demo verisi silindi."
./uret.sh
