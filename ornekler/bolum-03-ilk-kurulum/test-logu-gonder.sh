#!/usr/bin/env bash
# Bölüm 3 — Collector'a OTLP/HTTP üzerinden tek bir log kaydı gönderir.
# Kullanım:
#   export CLICKSTACK_API_KEY=<arayüzden kopyaladığınız Ingestion API Key>
#   ./test-logu-gonder.sh ["isteğe bağlı mesaj"]
set -euo pipefail

: "${CLICKSTACK_API_KEY:?Önce CLICKSTACK_API_KEY değişkenini ayarlayın (Add data penceresindeki anahtar).}"
MESAJ="${1:-Merhaba ClickStack!}"
SIMDI_NANO="$(date +%s)000000000"   # Unix zamanı, nanosaniye cinsinden

curl -sS -i "http://localhost:4318/v1/logs" \
  -H "Content-Type: application/json" \
  -H "authorization: ${CLICKSTACK_API_KEY}" \
  --data-binary @- <<JSON
{
  "resourceLogs": [{
    "resource": {
      "attributes": [
        { "key": "service.name", "value": { "stringValue": "ilk-servisim" } }
      ]
    },
    "scopeLogs": [{
      "scope": { "name": "elle-gonderim" },
      "logRecords": [{
        "timeUnixNano": "${SIMDI_NANO}",
        "severityText": "INFO",
        "body": { "stringValue": "${MESAJ}" }
      }]
    }]
  }]
}
JSON
echo
