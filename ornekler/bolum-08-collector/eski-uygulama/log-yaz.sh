#!/bin/sh
# OpenTelemetry bilmeyen "eski" bir ödeme uygulamasını taklit eder:
# Log'larını yalnızca bir dosyaya, düz metin olarak yazar. İçlerinde kart numarası ve e-posta da var.
DOSYA=/var/log/eski-uygulama/odeme.log
i=0
while true; do
  i=$((i + 1))
  zaman=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  tutar=$(( (i * 37) % 900 + 100 )).$(( i % 100 ))
  case $((i % 6)) in
    0) echo "$zaman [ERROR] odeme: Kart reddedildi kart=4111-1111-1111-$((1000 + i % 9000)) musteri=ayse.yilmaz@example.com tutar=$tutar" ;;
    1) echo "$zaman [WARN] banka: Banka cevabı yavaş sure_ms=$(( 800 + i % 700 ))" ;;
    *) echo "$zaman [INFO] odeme: Ödeme alındı siparis=S-$((5000 + i)) musteri=mehmet.kaya@example.com tutar=$tutar" ;;
  esac >> "$DOSYA"
  sleep 1
done
