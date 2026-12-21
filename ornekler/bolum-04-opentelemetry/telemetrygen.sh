#!/usr/bin/env bash
# Bölüm 4 — telemetrygen ile sentetik log, trace ve metrik üretir.
# telemetrygen container'ı, ClickStack container'ının ağını paylaşır (--network container:clickstack);
# bu sayede collector'a "localhost:4317" adresinden ulaşır. Linux, macOS ve Windows'ta aynı şekilde çalışır.
# Kullanım: export CLICKSTACK_API_KEY=...; ./telemetrygen.sh
set -euo pipefail
: "${CLICKSTACK_API_KEY:?Önce CLICKSTACK_API_KEY değişkenini ayarlayın.}"

IMAJ="ghcr.io/open-telemetry/opentelemetry-collector-contrib/telemetrygen:v0.165.0"

tg() {  # $1 = sinyal (logs|traces|metrics), geri kalanı telemetrygen bayrakları
  local sinyal=$1; shift
  local cikti
  if cikti=$(docker run --rm --network container:clickstack "$IMAJ" "$sinyal" \
      --otlp-endpoint localhost:4317 --otlp-insecure \
      --otlp-header "authorization=\"${CLICKSTACK_API_KEY}\"" \
      --rate 5 --duration 20s "$@" 2>&1); then
    echo "  ✓ $sinyal $*"
  else
    echo "  ✗ $sinyal başarısız oldu. telemetrygen'in hata mesajı:"
    echo "$cikti" | grep -E "FATAL|ERROR|Error" | tail -2
    exit 1
  fi
}

echo "Loglar gönderiliyor (her komut ~20 sn)..."
tg logs --service vitrin   --severity-text Info  --severity-number 9  --body "GET /urunler 200"
tg logs --service sepet    --severity-text Warn  --severity-number 13 --body "ödeme onayı yeniden deneniyor"
tg logs --service odeme    --severity-text Error --severity-number 17 --body "ödeme sağlayıcısı zaman aşımı"

echo "Trace'ler gönderiliyor..."
tg traces --service vitrin --child-spans 3 --span-duration 80ms  --status-code Ok
tg traces --service odeme  --child-spans 3 --span-duration 450ms --status-code Error

echo "Metrikler gönderiliyor..."
tg metrics --service vitrin --metric-type Sum       --otlp-metric-name http.server.requests --aggregation-temporality cumulative
tg metrics --service odeme  --metric-type Histogram --otlp-metric-name http.server.duration

echo "Bitti. Arayüzde son 15 dakikayı inceleyin."
