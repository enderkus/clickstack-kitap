# Bölüm 9 — Altyapıyı İzlemek: Nginx, PostgreSQL ve Redis

Kitaptaki anlatım: [`kitap/09-altyapi-entegrasyonlari.md`](../../kitap/09-altyapi-entegrasyonlari.md)

```bash
(cd ../bolum-07-nodejs && docker compose down)   # aynı proje adını kullanır
export CLICKSTACK_API_KEY=<anahtar>
docker compose up -d --build
./trafik.sh                    # Nginx üzerinden 100 istek + Redis yük testi
./pano-indir.sh                # belgelerdeki hazır dashboard'lar ve düzeltilmiş kopyaları
```

Uygulama: http://localhost:8088 (Nginx üzerinden)

- `ajan/config.yaml`: Nginx (JSON) ve PostgreSQL (CSV) log'ları, postgresql ve redis alıcıları, sağlık kontrolü filtresi
- `nginx/nginx.conf`: JSON erişim log'u (`erisim.log`)
- `postgres/izleme-kullanicisi.sql`: `pg_monitor` rolüyle izleme kullanıcısı
- `panolar/`: `pano-indir.sh`'nin indirdiği dashboard JSON'ları
