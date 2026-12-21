#!/usr/bin/env bash
# ClickStack belgelerindeki hazır dashboard'ları indirir.
# İki dashboard'un düzeltilmiş kopyalarını da üretir:
#   - Nginx: kutularda filtre yok, bütün log'ları sayıyor. Her kutuya ServiceName:"nginx" filtresi eklenir.
#   - PostgreSQL: postgresql.backends ve postgresql.db_size, Collector 0.167'de "gauge" değil "sum" türünde.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p panolar
ADRES=https://clickhouse-docs-assets.s3.us-east-1.amazonaws.com/examples
for ad in nginx-logs postgres-metrics postgres-logs redis-metrics; do
  curl -fsS -o "panolar/$ad-dashboard.json" "$ADRES/$ad-dashboard.json"
  echo "İndirildi: panolar/$ad-dashboard.json"
done
jq '(.tiles[].config.select[]? | select(.metricName == "postgresql.backends" or .metricName == "postgresql.db_size") | .metricType) = "sum"' \
  panolar/postgres-metrics-dashboard.json > panolar/postgres-metrics-dashboard-sum.json
echo "Oluşturuldu: panolar/postgres-metrics-dashboard-sum.json"
jq '.name = "nginx logs dashboard (filtreli)" | .tiles[].config |= (.where = "ServiceName:\"nginx\"" | .whereLanguage = "lucene")' \
  panolar/nginx-logs-dashboard.json > panolar/nginx-logs-dashboard-filtreli.json
echo "Oluşturuldu: panolar/nginx-logs-dashboard-filtreli.json"
