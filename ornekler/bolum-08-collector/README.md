# Bölüm 8 — OpenTelemetry Collector: Ajan Olarak Çalıştırmak

Kitaptaki anlatım: [`kitap/08-collector-ajan.md`](../../kitap/08-collector-ajan.md)

```bash
export CLICKSTACK_API_KEY=<anahtar>
./dogrula.sh                   # yapılandırmayı Collector'ı başlatmadan doğrular
docker compose up -d
./ajana-log-gonder.sh          # API anahtarı olmadan ajana bir log gönderir
./kesinti-deneyi.sh            # ~2 dk: ClickStack'i durdurup veri kaybını ölçer
docker compose down            # volume'ları da silmek için: docker compose down -v
```

- `ajan/config.yaml`: file_log (regex ile ayrıştırma), host_metrics, OTLP, maskeleme, kalıcı kuyruk
- `eski-uygulama/log-yaz.sh`: her saniye bir log satırı yazan "eski" uygulama
