# Bölüm 4 — OpenTelemetry'nin Temelleri

Kitaptaki anlatım: [`kitap/04-opentelemetry-temelleri.md`](../../kitap/04-opentelemetry-temelleri.md)

Önce Bölüm 3'teki ClickStack çalışıyor olmalı ve API anahtarı ayarlanmış olmalı:

```bash
export CLICKSTACK_API_KEY=<anahtar>
./trace-ve-log-gonder.sh          # iki span'li bir trace + o trace'e bağlı bir log
./metrik-gonder.sh 3              # gauge + sayaç, 5 sn arayla 3 ölçüm
./metrik-gonder.sh 2              # ikinci çalıştırma: sayaç sıfırlanmasını gösterir
./telemetrygen.sh                 # ~2,5 dk: vitrin/sepet/odeme servislerinden sentetik veri
```
