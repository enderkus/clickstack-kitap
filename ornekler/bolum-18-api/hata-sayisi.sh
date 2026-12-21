#!/usr/bin/env bash
# Bölüm 18: Son bir saatte servis başına hatalı span sayısı (5 dakikalık dilimler).
# Örnek: bir CI işinde, dağıtımdan sonra hata sayısı eşiği aşarsa işi başarısız saymak için.
set -euo pipefail
cd "$(dirname "$0")"
TRACES=$(./api.sh GET sources | jq -r '.data[] | select(.kind == "trace") | .id')
BITIS=$(( $(date +%s) * 1000 ))
BASLANGIC=$(( BITIS - 60 * 60 * 1000 ))
jq -n --arg kaynak "$TRACES" --argjson bas "$BASLANGIC" --argjson bit "$BITIS" '{
  startTime: $bas, endTime: $bit, granularity: "5m",
  series: [ { sourceId: $kaynak, aggFn: "count", where: "StatusCode:Error", groupBy: ["ServiceName"] } ]
}' | ./api.sh POST charts/series - \
  | jq -r '.data[] | "\(.ts_bucket / 1000 | strftime("%H:%M"))  \(.group[0])  \(."series_0.data") hata"'
