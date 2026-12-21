#!/usr/bin/env bash
# ClickHouse'a HTTP arayüzü (8123) üzerinden sorgu gönderir.
# Bölüm 3'teki uyarıyı hatırlayın: Bu kullanıcı adı ve parola (api/api) imajla birlikte gelir
# ve herkesçe bilinir. Port yalnızca 127.0.0.1'e açık olduğu için kendi bilgisayarınızda güvenlidir.
set -euo pipefail
SORGU="${1:-SELECT ServiceName, count() AS adet FROM otel_logs GROUP BY ServiceName ORDER BY adet DESC FORMAT JSONEachRow}"
curl -sS -u api:api 'http://localhost:8123/' --data-binary "$SORGU"
