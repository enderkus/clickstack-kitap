#!/usr/bin/env bash
# Bir sorguyu çalıştırır, sonucunu ve ClickHouse'un o sorgu için tuttuğu ölçümleri gösterir.
# Kullanım: ./olc.sh "SELECT ..."
#   sure_ms      : sorgunun süresi (milisaniye)
#   okunan_satir : sorgunun işlediği satır sayısı
#   islenen_veri : okunan sütunların sıkıştırılmamış boyutu (system.query_log: read_bytes)
#   diskten      : diskten (ya da önbellekten) okunan sıkıştırılmış veri (ReadCompressedBytes)
set -euo pipefail
KIMLIK="kitap-$(date +%s%N)"
docker exec clickstack clickhouse-client --query_id "$KIMLIK" --use_query_cache 0 \
  --output-format PrettyCompact --query "$1"
docker exec clickstack clickhouse-client --query "SYSTEM FLUSH LOGS"
docker exec clickstack clickhouse-client --output-format PrettyCompact --query "
  SELECT query_duration_ms AS sure_ms,
         formatReadableQuantity(read_rows) AS okunan_satir,
         formatReadableSize(read_bytes) AS islenen_veri,
         formatReadableSize(ProfileEvents['ReadCompressedBytes']) AS diskten
  FROM system.query_log
  WHERE query_id = '$KIMLIK' AND type = 'QueryFinish'"
