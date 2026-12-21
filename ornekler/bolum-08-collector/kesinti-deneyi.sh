#!/usr/bin/env bash
# ClickStack'i kısa bir süre durdurur, bu sırada ajanı da yeniden başlatır ve sonunda
# eski uygulamanın dosyasındaki satır sayısıyla ClickHouse'a ulaşan satır sayısını karşılaştırır.
set -euo pipefail
cd "$(dirname "$0")"
: "${CLICKSTACK_API_KEY:?Önce CLICKSTACK_API_KEY değişkenini ayarlayın.}"
ch() { docker exec clickstack clickhouse-client --query "$1"; }

BASLA=$(date -u +%Y-%m-%dT%H:%M:%SZ)
sleep 10
docker stop clickstack >/dev/null;              echo "$(date -u +%T)  ClickStack durduruldu"
sleep 15
docker compose restart ajan >/dev/null 2>&1;    echo "$(date -u +%T)  Ajan yeniden başlatıldı"
sleep 10
docker start clickstack >/dev/null;             echo "$(date -u +%T)  ClickStack yeniden başlatıldı"
sleep 15
BITIS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
echo "Kuyruktaki verilerin gönderilmesi bekleniyor (45 sn)..."
sleep 45

DOSYA=$(docker compose exec -T eski-uygulama sh -c \
  "awk '\$1 >= \"$BASLA\" && \$1 <= \"$BITIS\"' /var/log/eski-uygulama/odeme.log | wc -l" | tr -d ' ')
A=${BASLA%Z}; A=${A/T/ }; B=${BITIS%Z}; B=${B/T/ }
TOPLAM=$(ch "SELECT count() FROM otel_logs WHERE ServiceName = 'eski-odeme' AND Timestamp BETWEEN '$A' AND '$B'")
BENZERSIZ=$(ch "SELECT uniqExact(Timestamp, Body) FROM otel_logs WHERE ServiceName = 'eski-odeme' AND Timestamp BETWEEN '$A' AND '$B'")
echo "Aralık: $A - $B (UTC)"
echo "  Dosyadaki satır sayısı:       $DOSYA"
echo "  ClickHouse'taki kayıt sayısı: $TOPLAM (benzersiz: $BENZERSIZ)"
