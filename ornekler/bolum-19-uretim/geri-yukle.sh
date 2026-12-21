#!/usr/bin/env bash
# Bölüm 19: yedekle.sh ile alınmış bir yedeği YENİ ve BOŞ bir ClickStack all-in-one'a yükler.
# Arayüzde hesap OLUŞTURMADAN çalıştırın; hesaplar ve anahtarlar yedekten gelir.
# Kullanım: ./geri-yukle.sh <yedek-klasörü> [container-adı]   (varsayılan: clickstack)
#
# Sıra önemli: önce ClickHouse, sonra MongoDB. MongoDB'den takım geri gelince Collector
# yapılandırmasını alıp veri (kendi metrikleri dahil) yazmaya başlar.
set -euo pipefail
[ -d "${1:-}" ] || { echo "Kullanım: $0 <yedek-klasörü> [container-adı]" >&2; exit 1; }
YEDEK="$(cd "$1" && pwd)"; C="${2:-clickstack}"   # betiğin klasörüne geçmeden önce tam yol
cd "$(dirname "$0")"
[ -f "$YEDEK/mongo.archive.gz" ] && [ -f "$YEDEK/clickhouse-default.zip" ] || { echo "Eksik yedek: $YEDEK" >&2; exit 1; }
CH() { docker exec "$C" clickhouse-client --query "$1"; }

# Güvenlik: yalnızca hiç hesap açılmamış bir kuruluma yükle
if ! docker exec "$C" curl -s http://localhost:8080/api/installation | grep -q '"isTeamExisting":false'; then
  echo "Bu kurulumda zaten bir takım var. Geri yükleme yalnızca yeni ve boş bir kuruluma yapılır." >&2
  exit 1
fi

echo "1) ClickHouse geri yükleniyor"
if ! docker exec "$C" test -f /etc/clickhouse-server/config.d/yedek.xml; then
  docker cp ../bolum-16-veri/yedek.xml "$C":/etc/clickhouse-server/config.d/yedek.xml
  sleep 5
fi
# Collector yeni kurulumda tabloları kendi varsayılan tanımıyla (boş olarak) oluşturur.
# Yedekteki tanımlar farklı olabilir (ör. Bölüm 16'daki sütun ve TTL), bu yüzden boş tabloları kaldırıyoruz.
SATIR=$(CH "SELECT sum(rows) FROM system.parts WHERE active AND database = 'default'")
[ "$SATIR" = 0 ] || { echo "default veritabanında $SATIR satır var; durduruldu." >&2; exit 1; }
for T in $(CH "SELECT name FROM system.tables WHERE database = 'default' ORDER BY engine = 'MaterializedView' DESC"); do
  CH "DROP TABLE default.\`$T\` SYNC"
done
DOSYA=/var/lib/clickhouse/yedekler/geri-yukle.zip
docker exec "$C" mkdir -p /var/lib/clickhouse/yedekler
docker cp "$YEDEK/clickhouse-default.zip" "$C:$DOSYA"
docker exec "$C" chown clickhouse:clickhouse "$DOSYA"
CH "RESTORE DATABASE default FROM File('$DOSYA')" | sed 's/^/   /'
docker exec "$C" rm -f "$DOSYA"

echo "2) MongoDB geri yükleniyor"
docker run --rm -i --network "container:$C" mongo:5.0.32-focal \
  mongorestore --uri mongodb://localhost:27017 --archive --gzip --drop < "$YEDEK/mongo.archive.gz" 2>&1 \
  | tail -1 | sed 's/^/   /'

echo "Tamam. Tablo başına satır sayısı:"
docker exec "$C" clickhouse-client --format PrettyCompactMonoBlock --query \
  "SELECT table, sum(rows) AS satir FROM system.parts WHERE active AND database = 'default' GROUP BY table ORDER BY table"
