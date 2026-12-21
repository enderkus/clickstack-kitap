#!/usr/bin/env bash
# Web servisine (Node.js) karışık istekler gönderir. Her istek katalog servisine (Python) de uğrar.
# Kullanım: ./trafik.sh [istek_sayısı]   (varsayılan 40)
set -euo pipefail
ADET="${1:-40}"
URL="${WEB_URL:-http://localhost:3000}"
for i in $(seq 1 "$ADET"); do
  yontem=GET
  case $((i % 8)) in
    0)   yol="/rapor" ;;
    1)   yol="/" ;;
    2)   yol="/kitap/99" ;;
    3)   yol="/sepet/$((i % 4 + 1))?adet=2"; yontem=POST ;;
    *)   yol="/kitap/$((i % 5 + 1))" ;;
  esac
  kod=$(curl -s -o /dev/null -w '%{http_code}' -X "$yontem" "$URL$yol" || true)
  printf '%-4s %-22s %s\n' "$yontem" "$yol" "$kod"
done
