#!/usr/bin/env bash
# Bölüm 18: Son bir saatteki hatalı span'leri getirir (Search API).
# Kullanım: ./ara.sh ['Lucene filtresi']   (varsayılan: StatusCode:Error)
set -euo pipefail
cd "$(dirname "$0")"
FILTRE="${1:-StatusCode:Error}"
SECIM="Timestamp, ServiceName, SpanAttributes['url.path'] AS yol, SpanAttributes['http.response.status_code'] AS durum, round(Duration / 1e6) AS sure_ms"
TRACES=$(./api.sh GET sources | jq -r '.data[] | select(.kind == "trace") | .id')
jq -n --arg kaynak "$TRACES" --arg filtre "$FILTRE" --arg secim "$SECIM" \
      --arg bas "$(date -u -d '-1 hour' +%Y-%m-%dT%H:%M:%SZ)" '{
  sourceId: $kaynak, startTime: $bas, where: $filtre, select: $secim, maxResults: 5
}' | ./api.sh POST search -
