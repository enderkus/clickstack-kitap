# Bölüm 6 — Python Uygulamasını Enstrümante Etmek

Kitaptaki anlatım: [`kitap/06-python-enstrumantasyon.md`](../../kitap/06-python-enstrumantasyon.md)

```bash
export CLICKSTACK_API_KEY=<anahtar>
docker compose up -d --build
curl -s localhost:5000/kitaplar
./trafik.sh 60
for i in 1 2 3 4; do curl -s -X POST localhost:5000/kitaplar/5/satin-al; echo; done
docker compose down
```

- `katalog/`: Flask uygulaması (`app.py`), elle eklenen span ve metrik (`ozel.py`), Dockerfile
- `veritabani.sql`: PostgreSQL'e yüklenen beş kitap
