#!/usr/bin/env bash
# Ödeme servisinde canlı bir arıza taklit eder: belirtilen süre boyunca her saniye bir hata log'u gönderir.
# Kullanım: ./ariza-simule.sh [saniye]   (varsayılan 180)
set -euo pipefail
: "${CLICKSTACK_API_KEY:?CLICKSTACK_API_KEY ayarlı değil}"
SURE=${1:-180}
ADRES=${ADRES:-http://localhost:4318}

echo "Arıza başladı: $SURE saniye boyunca saniyede bir hata log'u gönderilecek."
for i in $(seq "$SURE"); do
  simdi=$(date +%s%N)
  curl -s -o /dev/null -w "%{http_code} " -X POST "$ADRES/v1/logs" \
    -H "Content-Type: application/json" -H "authorization: $CLICKSTACK_API_KEY" \
    -d '{"resourceLogs":[{"resource":{"attributes":[
          {"key":"service.name","value":{"stringValue":"odeme-api"}},
          {"key":"service.version","value":{"stringValue":"1.9.1"}},
          {"key":"deployment.environment.name","value":{"stringValue":"uretim"}}]},
        "scopeLogs":[{"logRecords":[{"timeUnixNano":"'"$simdi"'","severityText":"error","severityNumber":17,
          "body":{"stringValue":"Ödeme sağlayıcısı zaman aşımı (5000 ms)"},
          "attributes":[{"key":"odeme.yontemi","value":{"stringValue":"kredi-karti"}}]}]}]}]}'
  (( i % 30 == 0 )) && echo " ($i sn)"
  sleep 1
done
echo
echo "Arıza bitti."
