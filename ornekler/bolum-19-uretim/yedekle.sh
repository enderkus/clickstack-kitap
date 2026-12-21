#!/usr/bin/env bash
# Bölüm 19: ClickStack all-in-one'ın tam yedeği.
#   - MongoDB  : hesaplar, takım, anahtarlar, kaynaklar, dashboard'lar, alarmlar, webhook'lar
#   - ClickHouse: telemetri (default veritabanı; Bölüm 16'daki BACKUP komutu)
# Kullanım: ./yedekle.sh [container-adı]          (varsayılan: clickstack)
# Çıktı   : yedekler/<UTC-zaman>/mongo.archive.gz ve yedekler/<UTC-zaman>/clickhouse-default.zip
# Yedekleri bu makinenin dışına (başka bir disk, nesne deposu) kopyalamayı unutmayın.
set -euo pipefail
cd "$(dirname "$0")"
C="${1:-clickstack}"
ZAMAN=$(date -u +%Y%m%dT%H%M%SZ)
HEDEF="yedekler/$ZAMAN"
mkdir -p "$HEDEF"

echo "1) MongoDB yedeği"
# İmajda mongodump yok. Resmî mongo imajındaki aracı, ClickStack container'ının ağ alanında
# çalıştırıyoruz; böylece 27017 portunu dışarı açmak gerekmiyor.
docker run --rm --network "container:$C" mongo:5.0.32-focal \
  mongodump --uri mongodb://localhost:27017/hyperdx --archive --gzip \
  > "$HEDEF/mongo.archive.gz" 2> "$HEDEF/mongodump.log"
LC_ALL=C grep -o 'done dumping hyperdx\.[a-z]* ([0-9]* documents\?)' "$HEDEF/mongodump.log" | sed 's/^/   /'

echo "2) ClickHouse yedeği"
# BACKUP'ın yazabileceği klasörü tanımla (container yeniden oluşturulunca kaybolur, Bölüm 16)
if ! docker exec "$C" test -f /etc/clickhouse-server/config.d/yedek.xml; then
  docker cp ../bolum-16-veri/yedek.xml "$C":/etc/clickhouse-server/config.d/yedek.xml
  sleep 5   # ClickHouse yapılandırmayı kendiliğinden yeniden okur
fi
DOSYA="/var/lib/clickhouse/yedekler/default-$ZAMAN.zip"
docker exec "$C" clickhouse-client --query "BACKUP DATABASE default TO File('$DOSYA')" | sed 's/^/   /'
docker cp "$C:$DOSYA" "$HEDEF/clickhouse-default.zip"
docker exec "$C" rm -f "$DOSYA"   # aynı diskte duran yedek, yedek değildir

echo "Yedek hazır: $HEDEF"
ls -la "$HEDEF" | sed 's/^/   /'
