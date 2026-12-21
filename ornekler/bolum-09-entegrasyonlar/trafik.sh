#!/usr/bin/env bash
# Nginx üzerinden Kitapçı'ya istek gönderir ve Redis'e biraz yük bindirir.
# Kullanım: ./trafik.sh [istek_sayısı]   (varsayılan 100)
set -euo pipefail
cd "$(dirname "$0")"
N=${1:-100}
ADRES=http://localhost:8088
for i in $(seq 1 "$N"); do
  case $((i % 10)) in
    0) yol=/rapor ;;
    1|2|3) yol=/ ;;
    4) yol=/kitap/99 ;;           # olmayan kitap: 404
    5) yol=/olmayan-sayfa ;;      # web'de böyle bir yol yok: 404
    9) curl -s -o /dev/null -X POST "$ADRES/sepet/$((i % 4 + 1))?adet=1" || true; continue ;;  # satın alma: UPDATE
    *) yol=/kitap/$((i % 5 + 1)) ;;
  esac
  curl -s -o /dev/null "$ADRES$yol" || true
done
echo "$N istek Nginx üzerinden gönderildi."
# Redis: 20.000 SET/GET komutu (redis-benchmark, Redis imajının içinde gelir)
docker compose exec -T redis redis-benchmark -q -n 20000 -c 10 -t set,get
