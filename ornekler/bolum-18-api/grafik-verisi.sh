#!/usr/bin/env bash
# Bölüm 18: Son bir saatte servis başına span sayısı ve ortalama süre (15 dakikalık dilimler).
set -euo pipefail
cd "$(dirname "$0")"
TRACES=$(./api.sh GET sources | jq -r '.data[] | select(.kind == "trace") | .id')
BITIS=$(( $(date +%s) * 1000 ))
BASLANGIC=$(( BITIS - 60 * 60 * 1000 ))
jq -n --arg kaynak "$TRACES" --argjson bas "$BASLANGIC" --argjson bit "$BITIS" '{
  startTime: $bas, endTime: $bit, granularity: "15m",
  series: [
    { sourceId: $kaynak, aggFn: "count",                  where: "", groupBy: ["ServiceName"] },
    { sourceId: $kaynak, aggFn: "avg",   field: "Duration", where: "", groupBy: ["ServiceName"] }
  ]
}' | ./api.sh POST charts/series -
