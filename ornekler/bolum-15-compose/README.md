# Bölüm 15 — Docker Compose ile Kurulum ve Güvenlik

ClickStack'in bileşenlerini (ClickHouse, MongoDB, Collector, arayüz) ayrı container'larda, parolalı ve
en az yetkiyle çalıştıran kurulum. Arayüze önündeki Nginx üzerinden HTTPS ile erişilir.

| Dosya | Ne işe yarar? |
|---|---|
| `hazirla.sh` | `.env` dosyasını rastgele parolalarla ve kendinden imzalı TLS sertifikasını (`tls/`) üretir. Var olanlara dokunmaz. |
| `docker-compose.yml` | Beş servis: `ch-server`, `db` (MongoDB), `otel-collector`, `app` (arayüz + API), `nginx` (HTTPS). |
| `clickhouse/kullanicilar.sh` | ClickHouse ilk açılışta `otel` veritabanını, `clickstack_ingest` (yazma) ve `clickstack_ui` (okuma) kullanıcılarını oluşturur. |
| `nginx/clickstack.conf` | TLS sonlandırma ve arayüze ters vekil. |
| `dogrula.sh` | Uçtan uca sınama: OTLP ile log gönderir, okur, yetki kısıtlamalarını dener. |
| `.gitignore` | `.env`, `tls/` ve `.volumes/` kaynak kontrolüne girmesin. |

## Kullanım

```bash
docker stop clickstack            # Bölüm 3'teki tek container'lı kurulum açıksa (portlar çakışır)
./hazirla.sh
docker compose up -d
# Tarayıcıda https://localhost:8443 → sertifika uyarısını kabul edin → hesap oluşturun
# Team settings → API keys → Ingestion API Key'i kopyalayın
export CLICKSTACK_API_KEY=...
./dogrula.sh
```

Kapatmak: `docker compose down` (veriler `.volumes/` altında kalır). Tamamen silmek: `docker compose down`
ve ardından `.volumes/` klasörünü silin (dosyalar container içinden root olarak yazıldığı için
`docker run --rm -v "$PWD":/w alpine:3.23 rm -rf /w/.volumes` gerekebilir).

## Test edilen sürümler

clickhouse/clickstack 2.49.0, clickhouse/clickstack-otel-collector 2.49.0,
clickhouse/clickhouse-server 26.10.3.7-alpine, mongo 5.0.32-focal, nginx 1.30.9-alpine.
