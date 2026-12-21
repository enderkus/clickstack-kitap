# Bölüm 14 — Oturum Kaydı (Session Replay)

| Dosya | Ne işe yarar? |
|---|---|
| `docker-compose.yml` | Kitapçı'nın tarayıcı arayüzünü (`vitrin`) `http://localhost:8090` adresinde başlatır. |
| `vitrin/src/uygulama.js` | Sayfanın JavaScript kodu. ClickStack tarayıcı SDK'sı burada başlatılır. İçinde bilerek bırakılmış bir hata var (kupon kutusu). |
| `vitrin/index.html` | Kitap listesi, satın alma düğmeleri, kupon ve bülten formları. |
| `vitrin/default.conf.template` | Nginx ayarı: `/api/` isteklerini Bölüm 7'deki `web` servisine, `/otel/` isteklerini API anahtarını ekleyerek ClickStack'e iletir. |
| `vitrin/Dockerfile` | İki aşamalı imaj: önce esbuild ile kodu SDK'yla birlikte paketler, sonra Nginx ile sunar. |
| `vitrin/package.json`, `package-lock.json` | SDK ve araç sürümleri (sabitlenmiş). |

## Ön koşul

Bölüm 9'daki yığın çalışıyor olmalı (`web`, `katalog`, PostgreSQL), çünkü vitrin onların API'sini kullanır.

## Kullanım

```bash
export CLICKSTACK_API_KEY=...       # ClickStack → Team settings → API keys → Ingestion API Key
docker compose up -d --build
```

Tarayıcıda `http://localhost:8090` adresini açıp gezinin. Ardından ClickStack'te sol menüden **Client sessions**'a gidin.

Aynı gezintiyi tekrarlanabilir şekilde yapmak için kitabın Playwright betiği:

```bash
../../araclar/ekran-goruntusu/calistir.sh bolum-14-kullanici.js            # giriş yapan kullanıcı
TRACE_GIRIS=0 ../../araclar/ekran-goruntusu/calistir.sh bolum-14-kullanici.js   # anonim kullanıcı
```

## Test edilen sürümler

ClickStack 2.49.0, `@clickhouse/clickstack-browser` 1.2.1, `@opentelemetry/api` 1.9.1,
`@opentelemetry/browser-sdk` 0.6.0, esbuild 0.28.2, node:24.12-alpine, nginx:1.30.9-alpine.
