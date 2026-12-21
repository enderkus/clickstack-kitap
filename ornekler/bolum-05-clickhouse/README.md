# Bölüm 5 — ClickHouse'a Giriş

Kitaptaki anlatım: [`kitap/05-clickhouse-giris.md`](../../kitap/05-clickhouse-giris.md)

Önce Demo Mağaza verisini yükleyin (bir kez yeterli):

```bash
export CLICKSTACK_API_KEY=<anahtar>
../ortak/demo-magaza/uret.sh
```

Sorgu dosyalarını sırayla çalıştırın:

```bash
./sorgu.sh 01-ilk-sorgular.sql
./sorgu.sh 02-zaman-ve-yuzdelik.sql
./sorgu.sh 03-map-sutunlari.sql
./04-sutun-tabanli-okuma.sh
./sorgu.sh 05-birincil-indeks.sql
./sorgu.sh 06-parcalar-ve-birlesme.sql
./sorgu.sh 07-ttl.sql
./sorgu.sh "SELECT version()"      # tek bir sorgu da verilebilir
./http-sorgu.sh "SELECT 1"          # HTTP arayüzü (api kullanıcısıyla)
```
