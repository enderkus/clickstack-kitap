#!/usr/bin/env bash
# Bölüm 19: ClickStack'in uçtan uca sağlık kontrolü.
# İmajın kendi sağlık kontrolü yalnızca arayüze bakar. Bu betik veri yolunun tamamını sınar:
#   1) Arayüz/API      : /api/health
#   2) ClickHouse      : /ping              (CLICKHOUSE_ADRES verilmişse)
#   3) Collector       : OTLP portu anahtarsız isteğe 401 veriyor mu?
#   4) Uçtan uca       : bir "nabız" log'u gönderir, REST API ile ClickStack'te görünmesini bekler
# Çıkış kodu 0 ise her şey yolunda, 1 ise en az bir adım başarısız. Cron'a ya da bir izleme
# sistemine bağlanabilir. Gerekenler: curl, jq.
#
# Ortam değişkenleri:
#   CLICKSTACK_API_KEY          Ingestion API key (veri gönderme)
#   CLICKSTACK_ERISIM_ANAHTARI  Personal access key ya da External API izinli kurum anahtarı
#   CLICKSTACK_ADRES            varsayılan http://localhost:8080
#   OTLP_ADRES                  varsayılan http://localhost:4318
#   CLICKHOUSE_ADRES            örn. http://localhost:8123 (boşsa adım atlanır)
#   BEKLEME_SN                  uçtan uca adım için en fazla bekleme, varsayılan 30
set -uo pipefail
: "${CLICKSTACK_API_KEY:?Ingestion API key gerekli}"
: "${CLICKSTACK_ERISIM_ANAHTARI:?Personal access key gerekli}"
ADRES="${CLICKSTACK_ADRES:-http://localhost:8080}"
OTLP="${OTLP_ADRES:-http://localhost:4318}"
API="$ADRES/api/api/v2"          # arayüz üzerinden REST API (Bölüm 18.2)
BEKLEME="${BEKLEME_SN:-30}"
SORUN=0
tamam() { printf '  %-12s TAMAM  %s\n' "$1" "$2"; }
hata()  { printf '  %-12s HATA   %s\n' "$1" "$2"; SORUN=1; }

echo "ClickStack sağlık kontrolü ($(date -u +%Y-%m-%dT%H:%M:%SZ))"

# 1) Arayüz
if YANIT=$(curl -fsS -m 5 "$ADRES/api/health" 2>&1); then
  tamam arayuz "sürüm $(jq -r .version <<<"$YANIT")"
else
  hata arayuz "$YANIT"
fi

# 2) ClickHouse
if [ -n "${CLICKHOUSE_ADRES:-}" ]; then
  if [ "$(curl -s -m 5 "$CLICKHOUSE_ADRES/ping")" = "Ok." ]; then tamam clickhouse "/ping"
  else hata clickhouse "/ping yanıt vermedi"; fi
fi

# 3) Collector
KOD=$(curl -s -m 5 -o /dev/null -w '%{http_code}' "$OTLP/v1/logs" -H 'Content-Type: application/json' -d '{}')
if [ "$KOD" = 401 ]; then tamam collector "OTLP portu açık, anahtar denetleniyor"
else hata collector "OTLP beklenen 401 yerine $KOD döndü"; fi

# 4) Uçtan uca: nabız log'u gönder, arama API'siyle bul
NABIZ="nabiz-$(date +%s)-$RANDOM"
GOVDE=$(jq -n --arg b "$NABIZ" --arg t "$(date +%s%N)" '{resourceLogs: [{
  resource: {attributes: [{key: "service.name", value: {stringValue: "saglik-kontrolu"}}]},
  scopeLogs: [{logRecords: [{timeUnixNano: $t, severityText: "INFO", body: {stringValue: $b}}]}]}]}')
KOD=$(curl -s -m 5 -o /dev/null -w '%{http_code}' "$OTLP/v1/logs" -H 'Content-Type: application/json' \
        -H "authorization: $CLICKSTACK_API_KEY" -d "$GOVDE")
if [ "$KOD" != 200 ]; then
  hata uctan-uca "nabız log'u gönderilemedi (HTTP $KOD)"
else
  LOGS=$(curl -s -m 10 "$API/sources" -H "Authorization: Bearer $CLICKSTACK_ERISIM_ANAHTARI" \
           | jq -r '.data[]? | select(.kind == "log") | .id' | head -1)
  BASLA=$(date +%s); BULUNDU=0
  while [ $(( $(date +%s) - BASLA )) -lt "$BEKLEME" ]; do
    SAYI=$(jq -n --arg k "$LOGS" --arg b "$NABIZ" '{sourceId: $k, where: ("Body:\"" + $b + "\""), maxResults: 1}' \
      | curl -s -m 10 -X POST "$API/search" -H "Authorization: Bearer $CLICKSTACK_ERISIM_ANAHTARI" \
             -H 'Content-Type: application/json' --data-binary @- | jq -r '.rows // 0' 2>/dev/null)
    if [ "${SAYI:-0}" -ge 1 ] 2>/dev/null; then BULUNDU=1; break; fi
    sleep 2
  done
  if [ "$BULUNDU" = 1 ]; then tamam uctan-uca "nabız log'u $(( $(date +%s) - BASLA )) sn içinde aranabilir oldu"
  else hata uctan-uca "nabız log'u $BEKLEME sn içinde görünmedi"; fi
fi

[ "$SORUN" = 0 ] && echo "Sonuç: sağlıklı" || echo "Sonuç: SORUN VAR"
exit "$SORUN"
