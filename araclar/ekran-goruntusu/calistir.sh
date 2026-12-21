#!/usr/bin/env bash
# Playwright betiklerini Docker içinde çalıştırır (yerelde Node/tarayıcı kurmaya gerek yok).
# Kullanım: ./calistir.sh <betik.js> [argümanlar...]
set -euo pipefail
cd "$(dirname "$0")"
KITAP_KOK="$(cd ../.. && pwd)"
# TRACE_ ile başlayan ortam değişkenlerini (ör. TRACE_SEPET) betiğe aktar
EKSTRA_ENV=$(env | LC_ALL=C grep -oE '^TRACE_[A-Z_]+' | sed 's/^/-e /' | tr '\n' ' ' || true)
# shellcheck disable=SC2086
docker run --rm --network host -u "$(id -u):$(id -g)" -e HOME=/tmp $EKSTRA_ENV \
  -e PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 \
  -e UI_URL="${UI_URL:-http://localhost:8080}" \
  -v "$PWD":/work -v "$KITAP_KOK/kitap/gorseller":/gorseller -v "$KITAP_KOK/ornekler":/ornekler:ro ${EK_BAGLA:-} -w /work \
  mcr.microsoft.com/playwright:v1.66.1-noble \
  sh -c '[ -d node_modules/playwright ] || npm install --silent --no-audit --no-fund >/dev/null 2>&1; node "$@"' _ "$@"
