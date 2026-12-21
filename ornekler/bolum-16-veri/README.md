# Bölüm 16 — Veriyi Yönetmek: Saklama, Yedek, Sıkıştırma ve Hız

Bütün komutlar Bölüm 3'teki all-in-one kurulumun ClickHouse'unda çalışır. SQL dosyalarını
`../bolum-05-clickhouse/sorgu.sh` ile çalıştırabilirsiniz: `../bolum-05-clickhouse/sorgu.sh "$(pwd)/01-yedek.sql"`

| Dosya | Ne işe yarar? |
|---|---|
| `yedek.xml` | ClickHouse'un `BACKUP` komutuyla yazabileceği klasörü tanımlar. |
| `01-yedek.sql` | `default` veritabanının yedeğini alır. |
| `02-saklama-suresi.sql` | Sinyal başına saklama süresi: log 14 gün, trace ve oturum 7 gün, metrik 90 gün. |
| `03-buyuk-tablo.sql` | Performans denemeleri için 3 milyon satırlık sentetik log tablosu (`kitap_deneme.loglar`). |
| `04-sorgu-yuku.sql` | ClickStack'in sorgularını ekrana göre (arama, dashboard, alarm...) gruplar. |
| `05-materyalize-sutun.sql` | `odeme.yontemi` attribute'unu `OdemeYontemi` sütununa çıkarır. |
| `olc.sh` | Bir sorguyu çalıştırıp süresini, işlediği veriyi (`read_bytes`) ve diskten okuduğu sıkıştırılmış veriyi (`ReadCompressedBytes`) gösterir. |
| `saklama-ortam.yml` | Bölüm 15'teki Compose kurulumu için saklama sürelerini ortam değişkenleriyle ayarlar. `RECONCILE` için Collector kullanıcısına `ALTER TTL` yetkisi gerekir. |

## Yedek klasörünü etkinleştirmek

```bash
docker cp yedek.xml clickstack:/etc/clickhouse-server/config.d/yedek.xml
docker exec clickstack sh -c 'mkdir -p /var/lib/clickhouse/yedekler && chown clickhouse:clickhouse /var/lib/clickhouse/yedekler'
```

Bu ayar container yeniden oluşturulursa kaybolur; yedek dosyaları ise `../bolum-03-ilk-kurulum/.volumes/ch_data/yedekler/` altında kalır.

## Önerilen sıra

`01-yedek.sql` → `03-buyuk-tablo.sql` ve `olc.sh` ile ölçümler → `05-materyalize-sutun.sql` → `02-saklama-suresi.sql` → `04-sorgu-yuku.sql`

## Temizlik

```bash
../bolum-05-clickhouse/sorgu.sh "DROP DATABASE IF EXISTS kitap_deneme"
```

## Test edilen sürümler

ClickStack 2.49.0 (ClickHouse 26.10.3.7).
