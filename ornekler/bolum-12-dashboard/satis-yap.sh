#!/usr/bin/env bash
# Kitapçı uygulamasında bilinen sayıda satış yapar: 5 İnce Memed, 4 Kürk Mantolu Madonna, 3 Saatleri Ayarlama Enstitüsü.
# Bölüm 9'daki uygulama yığınının (kitapci) çalışıyor olması gerekir.
set -euo pipefail
ADRES=${ADRES:-http://localhost:8088}

satis() {  # satis <kitap_id> <adet>
  for _ in $(seq "$2"); do
    curl -s -o /dev/null -w "kitap $1 -> HTTP %{http_code}\n" -X POST "$ADRES/sepet/$1?adet=1"
    sleep 5
  done
}

satis 1 5
satis 3 4
satis 4 3
echo "Toplam 12 satış yapıldı."
