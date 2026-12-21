#!/usr/bin/env bash
# Bölüm 18: ClickStack REST API'sine (v2) istek gönderir.
# Kullanım:
#   ./api.sh GET sources
#   ./api.sh POST charts/series istek.json
#   jq -n '{...}' | ./api.sh POST charts/series -     (gövde standart girdiden)
# Anahtar: Team Settings > API keys > Personal access key (ya da External API izinli kurum anahtarı)
# Adres: varsayılan olarak arka uç (8000). Yalnızca arayüz portu açıksa:
#   export CLICKSTACK_API=http://localhost:8080/api/api/v2
set -euo pipefail
: "${CLICKSTACK_ERISIM_ANAHTARI:?Önce Personal access key değerini bu değişkene koyun}"
API="${CLICKSTACK_API:-http://localhost:8000/api/v2}"
YONTEM="$1"; YOL="$2"; GOVDE="${3:-}"
ARGS=(-sS -X "$YONTEM" "$API/$YOL" -H "Authorization: Bearer $CLICKSTACK_ERISIM_ANAHTARI")
if [ -n "$GOVDE" ]; then
  ARGS+=(-H 'Content-Type: application/json' --data-binary @"$GOVDE")
fi
curl "${ARGS[@]}"
echo
