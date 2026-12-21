#!/usr/bin/env bash
# Ajana (localhost:14318) bir OTLP log'u gönderir. Dikkat: authorization başlığı YOK.
# Anahtarı ajan ekleyecek; uygulamaların anahtarı bilmesine gerek kalmaz.
set -euo pipefail
curl -sS -o /dev/null -w "Ajanın cevabı: HTTP %{http_code}\n" http://localhost:14318/v1/logs \
  -H 'Content-Type: application/json' \
  -d '{
  "resourceLogs": [{
    "resource": { "attributes": [ { "key": "service.name", "value": { "stringValue": "ajan-uzerinden" } } ] },
    "scopeLogs": [{
      "logRecords": [{
        "timeUnixNano": "'"$(date +%s)000000000"'",
        "severityText": "INFO",
        "body": { "stringValue": "Bu log ajan üzerinden geldi, uygulama API anahtarını bilmiyor." }
      }]
    }]
  }]
}'
