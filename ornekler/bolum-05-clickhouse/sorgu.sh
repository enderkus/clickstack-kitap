#!/usr/bin/env bash
# Bir .sql dosyasını ClickStack içindeki ClickHouse'ta çalıştırır.
# Kullanım: ./sorgu.sh 01-ilk-sorgular.sql
#           ./sorgu.sh "SELECT count() FROM otel_logs"     (doğrudan sorgu da verebilirsiniz)
set -euo pipefail
GIRDI="${1:?Bir .sql dosyası ya da sorgu verin.}"
# Dosya, bulunduğunuz klasöre ya da bu betiğin klasörüne göre verilebilir.
if [ -f "$GIRDI" ]; then DOSYA="$GIRDI"
elif [ -f "$(dirname "$0")/$GIRDI" ]; then DOSYA="$(dirname "$0")/$GIRDI"
else DOSYA=""; fi
if [ -n "$DOSYA" ]; then
  docker exec -i clickstack clickhouse-client --output-format PrettyCompact < "$DOSYA"
else
  docker exec clickstack clickhouse-client --output-format PrettyCompact --query "$GIRDI"
fi
