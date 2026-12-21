#!/usr/bin/env bash
# Aynı tablodan üç sorgu çalıştırır ve her birinin diskten ne kadar veri okuduğunu gösterir.
# Sonuçların kendisi bizi ilgilendirmiyor; bu yüzden ekrana basılmıyor (--format Null).
set -euo pipefail
ch() { docker exec clickstack clickhouse-client "$@"; }

ch --format Null --log_comment 'A: count()' \
   --query "SELECT count() FROM otel_traces"
ch --format Null --log_comment 'B: avg(Duration)' \
   --query "SELECT avg(Duration) FROM otel_traces WHERE ServiceName = 'odeme-api'"
ch --format Null --log_comment 'C: SELECT *' \
   --query "SELECT * FROM otel_traces WHERE ServiceName = 'odeme-api'"

ch --query "SYSTEM FLUSH LOGS"
ch --format PrettyCompact --query "
  SELECT * FROM (
  SELECT log_comment                    AS sorgu,
         read_rows                      AS okunan_satir,
         formatReadableSize(read_bytes) AS okunan_veri,
         query_duration_ms              AS sure_ms
  FROM system.query_log
  WHERE log_comment IN ('A: count()', 'B: avg(Duration)', 'C: SELECT *')
    AND type = 'QueryFinish'
  ORDER BY event_time_microseconds DESC
  LIMIT 3
  ) ORDER BY sorgu"
