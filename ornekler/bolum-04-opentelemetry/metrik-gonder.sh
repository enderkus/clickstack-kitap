#!/usr/bin/env bash
# Bölüm 4 — İki metrik gönderir:
#   kuyruk.uzunlugu   (Gauge): o anki değer; inip çıkabilir.
#   siparis.sayisi    (Sum, monoton, kümülatif): hep artan sayaç.
# Kullanım: export CLICKSTACK_API_KEY=...; ./metrik-gonder.sh [tekrar_sayisi]
set -euo pipefail
: "${CLICKSTACK_API_KEY:?Önce CLICKSTACK_API_KEY değişkenini ayarlayın.}"

TEKRAR="${1:-6}"
BASLANGIC="$(date +%s)000000000"   # Sayacın sıfırdan saymaya başladığı an
TOPLAM=0

for i in $(seq 1 "$TEKRAR"); do
  SIMDI="$(date +%s)000000000"
  KUYRUK=$(( RANDOM % 50 ))          # 0-49 arası rastgele bir kuyruk uzunluğu
  TOPLAM=$(( TOPLAM + RANDOM % 10 )) # sayaç her adımda 0-9 artar

  curl -sS -o /dev/null -w "  #$i kuyruk=$KUYRUK toplam_siparis=$TOPLAM -> HTTP %{http_code}\n" \
    "http://localhost:4318/v1/metrics" \
    -H "Content-Type: application/json" -H "authorization: ${CLICKSTACK_API_KEY}" \
    --data-binary @- <<JSON
{ "resourceMetrics": [{
  "resource": { "attributes": [
    { "key": "service.name", "value": { "stringValue": "siparis-servisi" } } ] },
  "scopeMetrics": [{ "scope": { "name": "kitap-ornegi" },
    "metrics": [
      { "name": "kuyruk.uzunlugu", "unit": "{is}", "description": "Bekleyen iş sayısı",
        "gauge": { "dataPoints": [
          { "asInt": "${KUYRUK}", "timeUnixNano": "${SIMDI}",
            "attributes": [ { "key": "kuyruk.adi", "value": { "stringValue": "odeme" } } ] } ] } },
      { "name": "siparis.sayisi", "unit": "{siparis}", "description": "Oluşturulan toplam sipariş",
        "sum": { "aggregationTemporality": 2, "isMonotonic": true, "dataPoints": [
          { "asInt": "${TOPLAM}", "startTimeUnixNano": "${BASLANGIC}", "timeUnixNano": "${SIMDI}" } ] } }
    ] }] }] }
JSON
  if [ "$i" -lt "$TEKRAR" ]; then sleep 5; fi
done
