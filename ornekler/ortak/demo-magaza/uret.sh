#!/usr/bin/env bash
# Demo Mağaza veri setini üretip ClickStack'e gönderir (bkz. uret.py).
# Python kurmanıza gerek yok: betik resmî Python imajında, clickstack-ag ağı üzerinden çalışır.
# Kullanım: export CLICKSTACK_API_KEY=...; ./uret.sh
#           ISTEK_SAYISI=3000 DAKIKA=30 ./uret.sh     (daha küçük bir veri seti)
set -euo pipefail
cd "$(dirname "$0")"
: "${CLICKSTACK_API_KEY:?Önce CLICKSTACK_API_KEY değişkenini ayarlayın.}"

docker run --rm --network clickstack-ag \
  -e CLICKSTACK_API_KEY \
  -e ISTEK_SAYISI="${ISTEK_SAYISI:-12000}" \
  -e DAKIKA="${DAKIKA:-60}" \
  -e TOHUM="${TOHUM:-42}" \
  -v "$(pwd)/uret.py:/uret.py:ro" \
  python:3.12-slim python -u /uret.py
