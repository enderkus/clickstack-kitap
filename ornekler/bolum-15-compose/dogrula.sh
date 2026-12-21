#!/usr/bin/env bash
# Bölüm 15: Kurulumu uçtan uca sınar.
# 1) OTLP/HTTP ile bir log gönderir, 2) ClickHouse'ta arayüz kullanıcısıyla okur,
# 3) kullanıcı yetkilerinin gerçekten kısıtlı olduğunu dener.
# Kullanım: export CLICKSTACK_API_KEY=...; ./dogrula.sh
set -uo pipefail
cd "$(dirname "$0")"
: "${CLICKSTACK_API_KEY:?Önce CLICKSTACK_API_KEY değişkenini ayarlayın (Team settings → API keys).}"
set -a; . ./.env; set +a

ch() {  # $1 = kullanıcı, $2 = parola, $3 = sorgu
  docker compose exec -T ch-server clickhouse client --user "$1" --password "$2" --query "$3" </dev/null 2>&1
}
hata_ozeti() {  # ClickHouse hata çıktısından yalnızca kodu ve adını al, ör. "Code: 497 (ACCESS_DENIED)"
  local metin; metin=$(cat)
  echo "$(echo "$metin" | grep -o 'Code: [0-9]*' | head -1) $(echo "$metin" | LC_ALL=C grep -o '([A-Z_]\+)' | head -1)"
}

ISARET="dogrulama-$(date +%s)"
ZAMAN=$(date +%s%N)
echo "1) OTLP/HTTP ile log gönderiliyor (işaret: $ISARET)"
curl -s -o /dev/null -w "   HTTP %{http_code}\n" -X POST "localhost:${OTLP_HTTP_PORT}/v1/logs" \
  -H "Content-Type: application/json" -H "authorization: ${CLICKSTACK_API_KEY}" -d @- <<JSON
{"resourceLogs":[{"resource":{"attributes":[{"key":"service.name","value":{"stringValue":"kurulum-testi"}}]},
 "scopeLogs":[{"logRecords":[{"timeUnixNano":"$ZAMAN","severityText":"info","severityNumber":9,
 "body":{"stringValue":"Compose kurulumu çalışıyor: $ISARET"}}]}]}]}
JSON
curl -s -o /dev/null -w "   Anahtarsız deneme: HTTP %{http_code}\n" -X POST "localhost:${OTLP_HTTP_PORT}/v1/logs" \
  -H "Content-Type: application/json" -d '{"resourceLogs":[]}'

echo "2) Collector'ın yazması bekleniyor (7 sn)..."
sleep 7
echo "   clickstack_ui ile okunan satır sayısı: $(ch clickstack_ui "$CH_UI_SIFRE" "SELECT count() FROM otel.otel_logs WHERE Body LIKE '%$ISARET%'")"

echo "3) Yetki denemeleri (hepsinin reddedilmesi gerekir)"
echo "   clickstack_ui INSERT     : $(ch clickstack_ui "$CH_UI_SIFRE" "INSERT INTO otel.otel_logs (Body) VALUES ('sahte')" | hata_ozeti)"
echo "   clickstack_ui DROP       : $(ch clickstack_ui "$CH_UI_SIFRE" "DROP TABLE otel.otel_logs" | hata_ozeti)"
echo "   clickstack_ingest DROP   : $(ch clickstack_ingest "$CH_INGEST_SIFRE" "DROP TABLE otel.otel_logs" | hata_ozeti)"
echo "   clickstack_ingest system : $(ch clickstack_ingest "$CH_INGEST_SIFRE" "SELECT count() FROM system.users" | hata_ozeti)"
echo "   default kullanıcısı      : $(ch default "" "SELECT 1" | hata_ozeti)"
