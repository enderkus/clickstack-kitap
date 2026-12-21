# Bölüm 3 — İlk Kurulum: On Dakikada ClickStack

Kitaptaki anlatım: [`kitap/03-ilk-kurulum.md`](../../kitap/03-ilk-kurulum.md)

Sırayla:

```bash
./baslat.sh                       # ClickStack'i başlatır, hazır olmasını bekler
# Tarayıcıda http://localhost:8080 → hesap oluşturun → Add data → Ingestion API Key'i kopyalayın
export CLICKSTACK_API_KEY=<anahtar>
./test-logu-gonder.sh             # tek bir log gönderir (isteğe bağlı: "kendi mesajınız")
./clickhouse-sorgu.sh             # log'u doğrudan ClickHouse'tan okur
./durdur.sh                       # container'ı siler, veriler .volumes/ içinde kalır
./durdur.sh --verileri-sil        # her şeyi siler (hesap dahil)
```

Sürümü değiştirmek için: `CLICKSTACK_SURUM=2.49.0 ./baslat.sh`
