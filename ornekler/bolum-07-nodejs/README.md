# Bölüm 7 — Node.js ve Dağıtık İzleme

Kitaptaki anlatım: [`kitap/07-nodejs-dagitik-izleme.md`](../../kitap/07-nodejs-dagitik-izleme.md)

```bash
export CLICKSTACK_API_KEY=<anahtar>
docker compose up -d --build
./trafik.sh 40
./traceparent-deneme.sh        # elle üretilmiş bir traceparent başlığıyla istek
docker compose down
```

- `web/`: Express + pino uygulaması. `otel.mjs`, ESM için gereken yükleyici kancasını kaydeder.
- Katalog servisi ve veritabanı Bölüm 6'dakinin aynısıdır.
