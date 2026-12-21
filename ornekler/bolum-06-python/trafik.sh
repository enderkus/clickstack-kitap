#!/usr/bin/env bash
# Katalog servisine karışık istekler gönderir: listeleme, tek kitap, olmayan kitap, satın alma, yavaş ve hatalı uç nokta.
# Kullanım: ./trafik.sh [istek_sayısı]   (varsayılan 60)
set -euo pipefail
ADET="${1:-60}"
URL="${KATALOG_URL:-http://localhost:5000}"
for i in $(seq 1 "$ADET"); do
  case $((i % 10)) in
    0)       yol="/hata" ;;
    1)       yol="/yavas" ;;
    2)       yol="/kitaplar/99" ;;
    3|4)     yol="/kitaplar/$((RANDOM % 5 + 1))/satin-al"; yontem=POST ;;
    *)       yol="/kitaplar/$((RANDOM % 5 + 1))" ;;
  esac
  if [ "$i" -eq 1 ] || [ $((i % 10)) -eq 5 ]; then yol="/kitaplar"; fi
  kod=$(curl -s -o /dev/null -w '%{http_code}' -X "${yontem:-GET}" "$URL$yol" || true)
  printf '%-4s %-28s %s\n' "${yontem:-GET}" "$yol" "$kod"
  unset yontem
done
