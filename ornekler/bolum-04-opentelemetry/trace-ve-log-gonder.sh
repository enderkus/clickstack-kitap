#!/usr/bin/env bash
# Bölüm 4 — Elle hazırlanmış bir trace (iki span) ve o trace'e bağlı bir log gönderir.
# Senaryo: "siparis-servisi" bir sipariş isteği alıyor (kök span),
#          bu sırada stok veritabanını sorguluyor (alt span) ve bir log yazıyor.
# Kullanım: export CLICKSTACK_API_KEY=...; ./trace-ve-log-gonder.sh
set -euo pipefail
: "${CLICKSTACK_API_KEY:?Önce CLICKSTACK_API_KEY değişkenini ayarlayın.}"

TRACE_ID="$(openssl rand -hex 16)"   # 32 hex karakter: tüm isteğin kimliği
KOK_SPAN="$(openssl rand -hex 8)"    # 16 hex karakter: kök span'in kimliği
ALT_SPAN="$(openssl rand -hex 8)"    # 16 hex karakter: alt span'in kimliği

# Zamanlar Unix nanosaniye cinsinden. (Bash 64-bit tamsayı aritmetiği yeterli.)
T0="$(date +%s)000000000"
ALT_BASLA=$(( T0 +  20000000 ))   # +20 ms
ALT_BITIS=$(( T0 + 140000000 ))   # +140 ms  -> alt span 120 ms sürdü
LOG_ZAMANI=$(( T0 + 150000000 ))  # +150 ms
KOK_BITIS=$(( T0 + 180000000 ))   # +180 ms  -> tüm istek 180 ms sürdü

KAYNAK='"resource": { "attributes": [
  { "key": "service.name",                "value": { "stringValue": "siparis-servisi" } },
  { "key": "service.version",             "value": { "stringValue": "1.4.2" } },
  { "key": "deployment.environment.name", "value": { "stringValue": "gelistirme" } }
] }'

gonder() {  # $1 = sinyal yolu (traces|logs), stdin = JSON gövde
  curl -sS -o /dev/null -w "  /v1/$1 -> HTTP %{http_code}\n" "http://localhost:4318/v1/$1" \
    -H "Content-Type: application/json" -H "authorization: ${CLICKSTACK_API_KEY}" --data-binary @-
}

gonder traces <<JSON
{ "resourceSpans": [{ ${KAYNAK},
  "scopeSpans": [{ "scope": { "name": "kitap-ornegi" },
    "spans": [
      { "traceId": "${TRACE_ID}", "spanId": "${KOK_SPAN}", "parentSpanId": "",
        "name": "POST /siparisler", "kind": 2,
        "startTimeUnixNano": "${T0}", "endTimeUnixNano": "${KOK_BITIS}",
        "attributes": [
          { "key": "http.request.method",       "value": { "stringValue": "POST" } },
          { "key": "http.route",                "value": { "stringValue": "/siparisler" } },
          { "key": "http.response.status_code", "value": { "intValue": "201" } },
          { "key": "musteri.id",                "value": { "stringValue": "M-1001" } }
        ],
        "status": { "code": 1 } },
      { "traceId": "${TRACE_ID}", "spanId": "${ALT_SPAN}", "parentSpanId": "${KOK_SPAN}",
        "name": "SELECT stok", "kind": 3,
        "startTimeUnixNano": "${ALT_BASLA}", "endTimeUnixNano": "${ALT_BITIS}",
        "attributes": [
          { "key": "db.system.name",  "value": { "stringValue": "postgresql" } },
          { "key": "db.query.text",   "value": { "stringValue": "SELECT adet FROM stok WHERE urun_id = \$1" } }
        ],
        "status": { "code": 0 } }
    ] }] }] }
JSON

gonder logs <<JSON
{ "resourceLogs": [{ ${KAYNAK},
  "scopeLogs": [{ "scope": { "name": "kitap-ornegi" },
    "logRecords": [{
      "timeUnixNano": "${LOG_ZAMANI}",
      "severityNumber": 9, "severityText": "INFO",
      "body": { "stringValue": "Sipariş oluşturuldu: S-5001" },
      "traceId": "${TRACE_ID}", "spanId": "${KOK_SPAN}",
      "attributes": [
        { "key": "siparis.id", "value": { "stringValue": "S-5001" } },
        { "key": "siparis.tutar", "value": { "doubleValue": 249.90 } }
      ] }] }] }] }
JSON

echo "Trace ID: ${TRACE_ID}"
