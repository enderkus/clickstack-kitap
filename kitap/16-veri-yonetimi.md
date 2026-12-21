# Bölüm 16 — Veriyi Yönetmek: Yedek, Hız, Saklama Süresi

Gözlemlenebilirlik verisi hiç durmadan gelir. Bir web servisi her istekte bir span ve birkaç log satırı üretir, her 10 saniyede bir metrik gönderir. Günde bir milyon istek alan orta boy bir sistem, günde milyonlarca satır demektir. Bu verinin ne kadarını, ne kadar süre saklayacağınıza ve onu ne kadar hızlı sorgulayabileceğinize baştan karar vermezseniz, bu kararı bir gün dolan bir disk sizin yerinize verir.

Bu bölümde ClickHouse'un kitap boyunca biriken verimizi nasıl sakladığına bakacağız. Saklama süresine dokunmadan önce yedek alacağız. 3 milyon satırlık bir deneme tablosunda sorguları ölçüp hızlandıracağız. En sonda da saklama sürelerini sinyal başına ayarlayacağız.

**Bu bölümde:**

- Verinin diskte ne kadar yer kapladığını ölçmeyi,
- ClickHouse'un `BACKUP` komutuyla yedek alıp geri yüklemeyi,
- Bir sorgunun ne kadar veri okuduğunu doğru ölçmeyi,
- Materyalize sütunlarla attribute sorgularını hızlandırmayı,
- Metin indekslerinin bedelini,
- Sinyal başına saklama süresi (TTL) belirlemeyi,
- Sorgu yükünün kaynağını bulmayı ve kapasite hesaplamayı öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-16-veri/`

## 16.1 Veri nereye gidiyor?

Kitap boyunca all-in-one kurulumumuza hatırı sayılır miktarda veri gönderdik: Demo Mağaza, Kitapçı uygulaması, altyapı metrikleri, alarm denemeleri. Bunlar diskte ne kadar yer tutuyor?

```sql
SELECT table,
       formatReadableSize(sum(data_compressed_bytes))   AS sikistirilmis,
       formatReadableSize(sum(data_uncompressed_bytes)) AS ham,
       round(sum(data_uncompressed_bytes) / sum(data_compressed_bytes), 1) AS oran,
       sum(rows) AS satir
FROM system.parts
WHERE database = 'default' AND active
GROUP BY table ORDER BY sum(data_compressed_bytes) DESC
```

```text
   ┌─table─────────────────────┬─sikistirilmis─┬─ham────────┬─oran─┬──satir─┐
1. │ otel_traces               │ 1.85 MiB      │ 16.08 MiB  │  8.7 │  52501 │
2. │ otel_metrics_gauge        │ 1.21 MiB      │ 84.67 MiB  │ 69.9 │ 156135 │
3. │ otel_metrics_sum          │ 1.04 MiB      │ 217.21 MiB │  208 │ 531683 │
4. │ otel_logs                 │ 807.86 KiB    │ 12.33 MiB  │ 15.6 │  34773 │
5. │ otel_metrics_histogram    │ 542.49 KiB    │ 50.89 MiB  │ 96.1 │  61764 │
6. │ otel_traces_kv_rollup_15m │ 24.54 KiB     │ 140.65 KiB │  5.7 │   4230 │
7. │ hyperdx_sessions          │ 7.05 KiB      │ 111.23 KiB │ 15.8 │    129 │
8. │ otel_logs_kv_rollup_15m   │ 5.95 KiB      │ 22.09 KiB  │  3.7 │    662 │
   └───────────────────────────┴───────────────┴────────────┴──────┴────────┘
```

Bölüm 1'de ClickHouse belgelerinin "en az 10 kat sıkıştırma" ifadesini aktarmış ve bunu kendimiz ölçeceğimizi söylemiştik. Kendi verimizde log'lar 16 kat, trace'ler 9 kat, metrikler 70 ile 208 kat arasında sıkışmış. Metrikler çok iyi sıkışıyor, çünkü aynı metrik adı, aynı attribute'lar ve birbirine yakın değerler binlerce kez tekrar ediyor. Trace'ler en az sıkışan sinyal. Bölüm 5'te gördüğümüz gibi `TraceId` ve `SpanId` rastgele üretilen kimlikler ve rastgele veri sıkışmaz.

Bu tablo yalnızca veriyi gösteriyor. 16.6'da göreceğimiz metin indeksleri ayrıca yer tutar. Kitaptaki log tablosunda bir satır ortalama 24 bayt veri ve 35 bayt indeks demek. Bu sayılar sizin verinizde farklı olacak. 16.10'da kendi kapasite hesabınızı nasıl yapacağınızı göreceğiz.

## 16.2 Önce yedek

Bölüm 5'te bir uyarı yazmıştık: Saklama süresini kısaltmak geri alınamaz, süresi dolan veri kalıcı olarak silinir. Bu bölümde hem saklama sürelerini değiştireceğiz hem de tablolara sütun ekleyeceğiz. O yüzden işe yedekle başlıyoruz.

ClickHouse'un yerleşik `BACKUP` komutu, tabloları ya da bütün bir veritabanını tek bir arşiv dosyasına yazar. Güvenlik nedeniyle ClickHouse yalnızca izin verilen klasörlere yedek yazar. All-in-one imajında böyle bir klasör tanımlı değil. Önce küçük bir ayar dosyası ekliyoruz (`yedek.xml`):

```xml
<clickhouse>
  <backups>
    <allowed_path>/var/lib/clickhouse/yedekler/</allowed_path>
  </backups>
</clickhouse>
```

```bash
cd ornekler/bolum-16-veri
docker cp yedek.xml clickstack:/etc/clickhouse-server/config.d/yedek.xml
docker exec clickstack sh -c 'mkdir -p /var/lib/clickhouse/yedekler && chown clickhouse:clickhouse /var/lib/clickhouse/yedekler'
```

ClickHouse ayar dosyalarındaki değişiklikleri birkaç saniye içinde kendisi okudu, yeniden başlatmaya gerek kalmadı. Şimdi yedeği alalım (`01-yedek.sql`):

```sql
BACKUP DATABASE default TO File('/var/lib/clickhouse/yedekler/default-2026-12-21.zip');
```

```text
0192ff42-9217-45eb-aa9b-c7ec639674d9	BACKUP_CREATED
```

Bütün ClickStack tabloları 0,18 saniyede yedeklendi. `system.backups` tablosu yedeğin ayrıntılarını gösteriyor: 1499 dosya, toplam 7,71 MiB, arşivde 4,97 MiB. Bölüm 3'teki kurulumda `/var/lib/clickhouse` klasörü bilgisayarınızdaki `.volumes/ch_data` klasörüne bağlı olduğu için yedek dosyasını orada da görebilirsiniz.

**Geri yüklemeyi denemediğiniz bir yedeğe güvenmeyin.** Yedekteki `otel_logs` tablosunu başka bir adla geri yükleyip satırları sayalım:

```sql
RESTORE TABLE default.otel_logs AS kitap_deneme.otel_logs_geri
FROM File('/var/lib/clickhouse/yedekler/default-2026-12-21.zip');

SELECT (SELECT count() FROM kitap_deneme.otel_logs_geri) AS yedekten,
       (SELECT count() FROM default.otel_logs) AS canli;
```

```text
   ┌─yedekten─┬─canli─┐
1. │    33910 │ 33919 │
   └──────────┴───────┘
```

Yedekte 33.910 satır var. Canlı tabloda 9 satır fazla, çünkü Kitapçı uygulaması yedekten sonra da log göndermeye devam etti. Geri yükleme çalışıyor.

> **Dikkat:** Bu örnekte yedek, verinin durduğu diskte duruyor. Disk bozulursa yedek de gider. Gerçek bir yedek başka bir diske, başka bir sunucuya ya da S3 gibi bir nesne deposuna yazılmalıdır. ClickHouse `BACKUP ... TO S3(...)` biçimini de destekler. Bir de şuna dikkat edin: Geri yüklenen tablo, yedeklenen tablonun TTL kuralını da taşır. Saklama süresinden daha eski bir yedeği geri yüklerseniz, ClickHouse o satırları kısa süre içinde yeniden silebilir.

> **Not:** `yedek.xml` container'ın içine kopyalandı. Container silinip yeniden oluşturulursa (Bölüm 13'te yaptığımız gibi) bu ayar kaybolur ve dosyayı yeniden kopyalamanız gerekir. Yedek dosyaları ise `.volumes/` altında olduğu için kalır.

## 16.3 Bir deneme tablosu

Kitaptaki veri, performansı ölçmek için fazla küçük. En büyük log tablomuzda 35 bin satır var. Bu yüzden `otel_logs` ile birebir aynı yapıda bir deneme tablosu oluşturup içine 3 milyon sentetik log satırı yazacağız (`03-buyuk-tablo.sql`):

```sql
CREATE DATABASE IF NOT EXISTS kitap_deneme;
CREATE TABLE kitap_deneme.loglar AS default.otel_logs;   -- sütunlar, indeksler, TTL: hepsi kopyalanır

INSERT INTO kitap_deneme.loglar
    (Timestamp, ServiceName, SeverityText, SeverityNumber, Body, ResourceAttributes, LogAttributes)
SELECT
    now64(9) - toIntervalMillisecond(number * 201)  AS Timestamp,   -- son ~7 gün
    ...
    map('http.route', yol,
        'odeme.yontemi', multiIf(h % 100 < 70, 'kredi-karti', h % 100 < 85, 'havale', h % 100 < 95, 'cuzdan', 'kapida-odeme'),
        'musteri.id', concat('m-', toString(h % 200000)),
        'istek.id', hex(cityHash64(number, 2)),
        ...)                                         AS LogAttributes
FROM numbers(3000000) ...
```

Her satırda 12 attribute var. Bazılarının az sayıda değeri var. Örneğin `odeme.yontemi` dört değer alıyor: kredi kartı yüzde 70, havale yüzde 15, cüzdan yüzde 10, kapıda ödeme yüzde 5. Bazıları ise neredeyse her satırda farklı: `istek.id` ve 200 bin farklı değeri olan `musteri.id`. Gerçek uygulamaların attribute'ları da böyledir.

```bash
../bolum-05-clickhouse/sorgu.sh "$(pwd)/03-buyuk-tablo.sql"
```

```text
   ┌───satir─┬─parca─┬─sikistirilmis─┬─ham────────┬─indeksler──┬─toplam_disk─┐
1. │ 3000000 │    11 │ 108.73 MiB    │ 998.05 MiB │ 113.85 MiB │ 222.79 MiB  │
   └─────────┴───────┴───────────────┴────────────┴────────────┴─────────────┘
```

3 milyon satır 3,5 saniyede yazıldı. Sıkıştırılmamış hâli 1 GB'a yakın olan veri, diskte 109 MiB tutuyor. İndeksler de bir o kadar yer kaplıyor. 16.6'da bu sayıya döneceğiz.

## 16.4 Hızı doğru ölçmek

Sorguları ölçmek için `olc.sh` betiğini yazdık. Betik sorguyu çalıştırıyor, ardından ClickHouse'un her sorgu için tuttuğu `system.query_log` kaydından dört değer gösteriyor:

```bash
./olc.sh "SELECT count() FROM kitap_deneme.loglar WHERE LogAttributes['odeme.yontemi'] = 'havale'"
```

```text
   ┌─count()─┐
1. │  449865 │
   └─────────┘
   ┌─sure_ms─┬─okunan_satir─┬─islenen_veri─┬─diskten───┐
1. │     114 │ 3.00 million │ 39.48 MiB    │ 91.97 MiB │
   └─────────┴──────────────┴──────────────┴───────────┘
```

- **sure_ms:** Sorgunun süresi. Makineden makineye ve o anki yüke göre değişir. Biz her sorguyu üç kez çalıştırıp hepsini not ettik.
- **okunan_satir:** Sorgunun incelediği satır sayısı.
- **islenen_veri:** `query_log`'daki `read_bytes` sütunu. Sorgunun işlediği sütunların sıkıştırılmamış boyutu.
- **diskten:** Diskten ya da işletim sisteminin önbelleğinden okunan sıkıştırılmış veri (`ReadCompressedBytes` sayacı).

İki veri ölçüsünü birlikte göstermemizin bir sebebi var. Yukarıdaki sorguda `islenen_veri` 39 MiB diyor. Bu, haritadan çıkarılan `odeme.yontemi` değerlerinin boyutu. `diskten` ise 92 MiB diyor. Bu da deneme tablosundaki `LogAttributes` sütununun diskteki boyutunun tamamı. Yani ClickHouse tek bir anahtarın değerini bulmak için bütün haritayı diskten okuyup açtı. Yalnızca `read_bytes`'a baksaydık bu maliyeti göremezdik.

### Bir attribute'a ulaşmanın yolları

Aynı `odeme.yontemi` attribute'una farklı biçimlerde ulaşan sorguları ölçtük:

| Sorgu | Süre (3 çalıştırma) | İşlenen veri | Diskten |
|---|---|---|---|
| `has(LogAttributeItems, 'odeme.yontemi=havale')` ile sayım | 3, 2, 2 ms | 0 B | 746 KiB, sonra 0 B |
| `LogAttributes['odeme.yontemi'] = 'havale'` ile sayım | 114, 105, 101 ms | 39,48 MiB | 91,97 MiB |
| `LogAttributes['odeme.yontemi']`'ye göre gruplama | 78, 91, 75 ms | 36,62 MiB | 91,97 MiB |
| Bütün haritayı okuyan bir sorgu (`length(LogAttributes) > 0`) | 92, 86, 97 ms | 643,08 MiB | 91,97 MiB |

Son üç satırın `diskten` değeri aynı. Haritadan bir anahtar okumakla haritanın tamamını okumak arasında disk açısından fark yok. ClickStack belgeleri de bunu söylüyor: Bir harita anahtarını sorgulamak için bütün harita sütunu okunur.

Birinci satır ise bambaşka. 3 milyon satır içinde 450 bin satırı saydı, ama haritaya hiç dokunmadı. İlk çalıştırmada diskten yalnızca 746 KiB okudu, sonraki çalıştırmalarda hiç okumadı. Bunu Bölüm 10'da tanıştığımız `LogAttributeItems` sütununa ve onun metin indeksine (`idx_log_attr_items`) borçlu. İndeks, her `anahtar=değer` çiftinin hangi satırlarda geçtiğini biliyor. ClickHouse soruyu doğrudan indeksten cevapladı. İndeks ilk okunduğunda ClickHouse'un metin indeksi önbelleklerine alındığı için sonraki çalıştırmalarda diske gitmeye gerek kalmadı. ClickStack belgeleri bu tekniğe **Map direct read** diyor.

ClickStack arayüzü bu yolu kendiliğinden kullanıyor. Bölüm 10'da gördüğümüz gibi, aramada `LogAttributes.odeme.yontemi:"havale"` yazdığınızda arayüz ClickHouse'a şu koşulu gönderiyor:

```sql
has(LogAttributeItems, concat('odeme.yontemi', '=', 'havale'))
```

Yani attribute'a göre **filtreleme** zaten hızlı. Ama değerin kendisine ihtiyaç duyulan her durumda, yani gruplamada, grafiklerde ve bir sütun olarak göstermede, bütün harita okunuyor. Bir sonraki tekniğin konusu bu.

## 16.5 Materyalize sütunlar

Bölüm 5'te ClickStack tablolarındaki `__hdx_materialized_...` sütunlarını görmüştük. ClickStack, `deployment.environment.name` gibi sık kullanılan değerleri haritadan çıkarıp kendi sütunlarına yazıyor. Biz de `odeme.yontemi` için aynısını yapalım:

```sql
ALTER TABLE kitap_deneme.loglar
    ADD COLUMN OdemeYontemi LowCardinality(String)
    MATERIALIZED LogAttributes['odeme.yontemi'] CODEC(ZSTD(3));
```

`MATERIALIZED` sütunun değeri, satır yazılırken verilen ifadeden hesaplanır ve ayrı bir sütun olarak diske yazılır. `LowCardinality`, az sayıda farklı değeri olan metinler için daha verimli bir saklama biçimi. Ödeme yöntemi tam da böyle. `CODEC(ZSTD(3))` ise ClickStack'in kendi materyalize sütunlarında kullandığı sıkıştırma.

Sütunu ekledikten hemen sonra ölçtük:

```bash
./olc.sh "SELECT OdemeYontemi, count() FROM kitap_deneme.loglar GROUP BY OdemeYontemi ORDER BY 2 DESC"
```

```text
   ┌─sure_ms─┬─okunan_satir─┬─islenen_veri─┬─diskten───┐
1. │      95 │ 3.00 million │ 643.08 MiB   │ 91.97 MiB │
   └─────────┴──────────────┴──────────────┴───────────┘
```

Sonuç doğru ama sorgu bütün haritayı okudu. Belgelerin de söylediği gibi, yeni sütun yalnızca **bundan sonra** yazılan satırlarda dolu. Eski satırlar için ClickHouse değeri her seferinde haritadan hesaplıyor. Eski satırları da doldurmak için:

```sql
ALTER TABLE kitap_deneme.loglar MATERIALIZE COLUMN OdemeYontemi SETTINGS mutations_sync = 1;
```

Bu bir **mutation**: Tablonun parçaları yeniden yazılıyor. 3 milyon satırlık tablomuzda 0,17 saniye sürdü. Milyarlarca satırda saatler sürebilir. Belgeler, gerekirse bunu gün gün (`IN PARTITION '2026-12-20'` ekleyerek) yapmayı öneriyor. Hiç yapmayıp eski verinin saklama süresi dolunca silinmesini beklemek de bir seçenek. Sonra yeniden ölçtük:

```text
   ┌─OdemeYontemi─┬─count()─┐
1. │ kredi-karti  │ 2099950 │
2. │ havale       │  449865 │
3. │ cuzdan       │  300561 │
4. │ kapida-odeme │  149624 │
   └──────────────┴─────────┘
   ┌─sure_ms─┬─okunan_satir─┬─islenen_veri─┬─diskten────┐
1. │       5 │ 3.00 million │ 2.86 MiB     │ 730.28 KiB │
   └─────────┴──────────────┴──────────────┴────────────┘
```

Diskten okunan veri 92 MiB'tan 730 KiB'a indi. Bu 120 kattan fazla bir fark. Süre de 75-90 ms'den 4-5 ms'ye düştü. Bedeli diskte 727 KiB'lık yeni bir sütun. Haritanın kendisi ise 92 MiB.

### Arayüzde kullanmak

Aynı sütunu gerçek `otel_logs` tablosuna da ekledik (`05-materyalize-sutun.sql`). Ödeme servisinin log'larında 1635 satırda `odeme.yontemi` attribute'u var.

ClickStack belgeleri, arayüzün materyalize sütunları kendiliğinden fark ettiğini söylüyor. Belgelere göre kullanıcı haritadaki asıl yolu yazmaya devam etse bile arayüz sorguyu bu sütunu kullanacak şekilde yeniden yazıyor. Belgelerdeki örnekte `ResourceAttributes.k8s.pod.name:"..."` filtresi, `PodName = '...'` koşuluna çevriliyor. 2.49.0'da bizim gözlemimiz farklıydı:

- Aramada `LogAttributes.odeme.yontemi:"havale"` filtresi, sütunu ekledikten sonra da materyalize sütuna değil `has(LogAttributeItems, ...)` biçimine çevrildi. ClickStack'in kendi `__hdx_materialized_deployment.environment.name` sütununa karşılık gelen filtrede de durum aynıydı. Bu sürümde Map direct read öncelikli görünüyor. Filtreleme için bunun pratik bir zararı yok, çünkü 16.4'te gördüğümüz gibi o yol da çok hızlı.
- Chart Explorer'da **Group By** alanına `LogAttributes['odeme.yontemi']` yazdığımızda, üretilen SQL haritaya erişmeye devam etti.
- ClickHouse da bu ifadeyi kendiliğinden yeni sütunla değiştirmiyor. Deneme tablosunda sütunu doldurduktan sonra `LogAttributes['odeme.yontemi']` ile yapılan gruplama yine 91,97 MiB okudu.

Gruplamada sütunun adını doğrudan yazmanız gerekiyor. **Group By** alanına `OdemeYontemi` yazdığımızda üretilen SQL yeni sütunu kullandı:

![Group By alanında materyalize sütun ve üretilen SQL](gorseller/bolum-16/01-materyalize-sutun-sql.png)

Dashboard'larınızda ve alarmlarınızda sık kullandığınız gruplamaları belirleyip bu sütunlara geçirmek, en ucuz hızlandırma yöntemlerinden biri.

> **İpucu:** Hangi attribute'ları materyalize etmeli? Dashboard'larda ve alarmlarda gruplama ya da hesaplama için sürekli kullanılan, az sayıda farklı değeri olan attribute'ları: servis sürümü, bölge, HTTP durum kodu, ödeme yöntemi gibi. Her attribute'u materyalize etmeyin. Her yeni sütun, yazma sırasında ek iş ve diskte ek yer demektir.

## 16.6 İndekslerin bedeli

16.4'te `has(LogAttributeItems, ...)` sorgusunun haritaya hiç dokunmadığını gördük. Bu hızın bir bedeli var. Deneme tablomuzdaki indekslerin boyutuna bakalım:

```sql
SELECT name, formatReadableSize(data_compressed_bytes) AS boyut
FROM system.data_skipping_indices
WHERE database = 'kitap_deneme' AND table = 'loglar'
ORDER BY data_compressed_bytes DESC
```

```text
   ┌─name─────────────────┬─boyut─────┐
1. │ idx_log_attr_items   │ 99.58 MiB │
2. │ idx_lower_body       │ 10.34 MiB │
3. │ idx_res_attr_items   │ 3.91 MiB  │
4. │ idx_log_attr_key     │ 12.00 KiB │
...
```

Attribute indeksi 99,58 MiB. Haritanın kendisinden (91,96 MiB) bile büyük. Sebebi, her satırda farklı olan `istek.id` ve `musteri.id` gibi attribute'lar. İndeks her farklı `anahtar=değer` çiftini ayrı bir kelime gibi saklıyor. Her satırda yeni bir değer, indekste yeni bir kayıt demek. Kitaptaki gerçek log tablosunda da durum benzer: Satır başına 24 bayt veriye karşılık 35 bayt indeks.

Bu bir kusur değil, bilinçli bir takas. ClickStack, disk alanı karşılığında herhangi bir attribute'a göre hızlı filtreleme sunuyor. Yine de iki sonucu var:

- Kapasite hesabı yaparken yalnızca veriyi değil, indeksleri de hesaba katın. `system.parts` tablosundaki `secondary_indices_compressed_bytes` sütunu bunu gösterir.
- Her istekte farklı olan ve kimsenin aramayacağı attribute'lar indeksi boş yere büyütür: rastgele kimlikler, zaman damgaları, ham sayılar. Bunları göndermemek yer kazandırır.

## 16.7 Saklama süresi (TTL)

Bölüm 5'te TTL'i küçük bir deneme tablosunda görmüştük. Şimdi ClickStack tablolarına bakalım:

```sql
SELECT table, extract(engine_full, 'TTL (.+?) SETTINGS') AS ttl
FROM system.tables WHERE database = 'default' AND engine_full LIKE '%TTL%'
```

```text
otel_logs                            toDateTime(Timestamp) + toIntervalDay(30)
otel_traces                          toDate(Timestamp) + toIntervalDay(30)
otel_metrics_gauge                   toDateTime(TimeUnix) + toIntervalDay(30)
otel_metrics_sum                     toDateTime(TimeUnix) + toIntervalDay(30)
...
hyperdx_sessions                     TimestampTime + toIntervalDay(30)
otel_logs_kv_rollup_15m              Timestamp + toIntervalDay(30)
otel_traces_kv_rollup_15m            Timestamp + toIntervalDay(30)
```

Bütün tablolarda süre 30 gün, ama ifadeler farklı. Her tablo kendi zaman sütununu kullanıyor: Log'larda `Timestamp`, metriklerde `TimeUnix`, oturum kayıtlarında `TimestampTime`. Bu farkın önemi hemen ortaya çıkacak.

ClickStack belgeleri, `otel_logs` tablosunun TTL'ini değiştirmek için şu örneği veriyor:

```sql
ALTER TABLE default.otel_logs MODIFY TTL TimestampTime + toIntervalDay(7);
```

Bu komutu `otel_logs` ile aynı yapıdaki deneme tablomuzda çalıştırdığımızda hata aldık:

```text
Code: 47. DB::Exception: ... Missing columns: 'TimestampTime' while processing:
'TimestampTime + toIntervalDay(7)'
```

`otel_logs` tablosunda `TimestampTime` diye bir sütun yok. Bu sütun yalnızca `hyperdx_sessions` tablosunda var. Belgelerdeki örnek bu sürümün log tablosuyla çalışmıyor. Doğrusu tablonun kendi ifadesini kullanmak: `toDateTime(Timestamp) + toIntervalDay(7)`. Bir TTL kuralını değiştirmeden önce `SHOW CREATE TABLE` ile tablonun mevcut kuralına bakın ve aynı sütunu kullanın.

### TTL nasıl siliyor?

Deneme tablomuz son 7 güne yayılmış 3 milyon satır içeriyor ve ClickStack'in log tablosu gibi günlere bölünmüş (`PARTITION BY toDate(Timestamp)`). Saat 04:20'de TTL'i 3 güne indirdik:

```sql
ALTER TABLE kitap_deneme.loglar MODIFY TTL toDateTime(Timestamp) + toIntervalDay(3);
```

Komut hemen döndü. Gün bölümlerine (partition) önce ve sonra baktık:

```sql
SELECT partition, count() AS parca, sum(rows) AS satir
FROM system.parts WHERE database = 'kitap_deneme' AND table = 'loglar' AND active
GROUP BY partition ORDER BY partition
```

```text
Önce                                 Sonra
┌─partition──┬─parca─┬──satir─┐       ┌─partition──┬─parca─┬──satir─┐
│ 2026-12-14 │     1 │ 343430 │       │ 2026-12-14 │     1 │      0 │
│ 2026-12-15 │     2 │ 429851 │       │ 2026-12-15 │     2 │      0 │
│ 2026-12-16 │     1 │ 429850 │       │ 2026-12-16 │     1 │      0 │
│ 2026-12-17 │     2 │ 429851 │       │ 2026-12-17 │     2 │      0 │
│ 2026-12-18 │     1 │ 429851 │       │ 2026-12-18 │     1 │ 429851 │
│ 2026-12-19 │     2 │ 429851 │       │ 2026-12-19 │     2 │ 429851 │
│ 2026-12-20 │     1 │ 429850 │       │ 2026-12-20 │     1 │ 429850 │
│ 2026-12-21 │     1 │  77466 │       │ 2026-12-21 │     1 │  77466 │
└────────────┴───────┴────────┘       └────────────┴───────┴────────┘
```

17 Aralık ve öncesi boşaldı, tablo 1,37 milyon satıra indi. Boşalan parçalar bir dakika sonra da listedeydi. Yedi dakika sonra baktığımızda listede yalnızca 18-21 Aralık kalmıştı. Boş parçaları ClickHouse arka planda kendisi temizliyor (`remove_empty_parts` ayarı, varsayılan olarak açık).

18 Aralık'a dikkat edin. Üç günlük sınır 18 Aralık saat 04:20'ye denk geliyordu. O günün ilk dört saatindeki satırların süresi dolmuştu, ama silinmediler. Tablodaki en eski satır hâlâ `2026-12-18 00:00:00`. Bunun sebebi ClickStack tablolarındaki `ttl_only_drop_parts = 1` ayarı. ClickHouse satırları tek tek silmek yerine, **bütün** satırlarının süresi dolmuş parçaları toptan atar. Satır satır silmek parçayı yeniden yazmak demektir, ağır bir işlemdir. Parça atmak ise neredeyse bedavadır. Bedeli şu: Günlere bölünmüş bir tabloda veri, saklama süresinden bir güne kadar daha uzun kalabilir.

Bir de zamanlama konusu var. Kuralı değiştirdiğimizde ClickHouse onu mevcut veriye hemen uyguladı (Bölüm 5'te gördüğümüz `materialize_ttl_after_modify` ayarı). Kural değişmediğinde ise süresi dolan veri birleştirme (merge) sırasında silinir. Belgelere göre ClickHouse bunu varsayılan olarak en erken 4 saatte bir dener (`merge_with_ttl_timeout = 14400` saniye). Yani saklama süresi "en geç bu kadar" değil, "en az bu kadar" anlamına gelir.

### Bir saklama politikası

Her sinyal aynı değerde değildir. Bizim önerdiğimiz başlangıç noktası şu (`02-saklama-suresi.sql`):

| Sinyal | Süre | Gerekçe |
|---|---|---|
| Log'lar | 14 gün | Olay incelemeleri genellikle birkaç gün içinde yapılır. İki hafta, bir önceki haftaya da bakabilmeyi sağlar |
| Trace'ler, oturum kayıtları | 7 gün | En hacimli ve en hızlı eskiyen veri |
| Metrikler | 90 gün | Az yer kaplar, "geçen aya göre nasılız?" sorusu için uzun süre değerlidir |

```sql
ALTER TABLE default.otel_logs               MODIFY TTL toDateTime(Timestamp) + toIntervalDay(14);
ALTER TABLE default.otel_logs_kv_rollup_15m MODIFY TTL Timestamp + toIntervalDay(14);
ALTER TABLE default.otel_traces             MODIFY TTL toDate(Timestamp) + toIntervalDay(7);
ALTER TABLE default.hyperdx_sessions        MODIFY TTL TimestampTime + toIntervalDay(7);
ALTER TABLE default.otel_metrics_gauge      MODIFY TTL toDateTime(TimeUnix) + toIntervalDay(90);
...
```

Özet tablolarını (`_kv_rollup_15m`) da kaynak tablolarıyla aynı süreye çektik. Dosyanın sonundaki sorgu, bütün tabloların yeni kurallarını listeliyor:

```text
    ┌─table──────────────────────────────┬─ttl───────────────────────────────────────┐
 1. │ hyperdx_sessions                   │ TimestampTime + toIntervalDay(7)          │
 2. │ otel_logs                          │ toDateTime(Timestamp) + toIntervalDay(14) │
 3. │ otel_logs_kv_rollup_15m            │ Timestamp + toIntervalDay(14)             │
 4. │ otel_metrics_exponential_histogram │ toDateTime(TimeUnix) + toIntervalDay(90)  │
 ...
 9. │ otel_traces                        │ toDate(Timestamp) + toIntervalDay(7)      │
10. │ otel_traces_kv_rollup_15m          │ Timestamp + toIntervalDay(7)              │
    └────────────────────────────────────┴───────────────────────────────────────────┘
```

Kitaptaki verimizin tamamı son iki güne ait olduğu için bu komutlar hiçbir satır silmedi. Kendi sisteminizde süreleri yasal yükümlülüklerinize ve ekibinizin ihtiyaçlarına göre belirleyin. Örneğin güvenlik denetimleri için bazı log'ları bir yıl saklamanız gerekebilir. Bölüm 14'te konuştuğumuz kişisel veriler içinse tersi geçerlidir: Gerekenden uzun saklamamak.

## 16.8 Yeni kurulumlarda saklama süresi

`ALTER TABLE` komutları var olan tabloları değiştirir. Collector ise tabloları ilk kez oluştururken hangi süreyi kullanacağını ortam değişkenlerinden okur. Bölüm 15'te Collector'ın günlüğünde şu satırı görmüştük:

```text
[seed] Table TTLs: logs=720h traces=720h metrics=720h sessions=720h (default 720h)
```

Bu değişkenler ClickStack'in kaynak kodunda tanımlı:

| Değişken | Etkisi |
|---|---|
| `HYPERDX_OTEL_EXPORTER_TABLES_TTL` | Bütün tablolar için varsayılan (720h = 30 gün) |
| `HYPERDX_OTEL_EXPORTER_LOGS_TTL` | Log tabloları |
| `HYPERDX_OTEL_EXPORTER_TRACES_TTL` | Trace tabloları |
| `HYPERDX_OTEL_EXPORTER_METRICS_TTL` | Metrik tabloları |
| `HYPERDX_OTEL_EXPORTER_SESSIONS_TTL` | Oturum kayıtları |
| `HYPERDX_OTEL_EXPORTER_RECONCILE_TABLE_TTL` | `true` ise var olan tabloların TTL'ini de bu değerlere getirir (varsayılan: `false`) |

Bunları Bölüm 15'teki Compose kurulumunda denedik. Örnek klasöründeki `saklama-ortam.yml`, Bölüm 15'in Compose dosyasının üstüne eklenen bir ek dosya:

```yaml
services:
  otel-collector:
    environment:
      HYPERDX_OTEL_EXPORTER_TABLES_TTL: 720h      # varsayılan: 30 gün
      HYPERDX_OTEL_EXPORTER_LOGS_TTL: 336h        # 14 gün
      HYPERDX_OTEL_EXPORTER_TRACES_TTL: 168h      # 7 gün
      HYPERDX_OTEL_EXPORTER_SESSIONS_TTL: 168h    # 7 gün
      HYPERDX_OTEL_EXPORTER_METRICS_TTL: 2160h    # 90 gün
      HYPERDX_OTEL_EXPORTER_RECONCILE_TABLE_TTL: "true"
```

```bash
cd ornekler/bolum-15-compose
docker compose -f docker-compose.yml -f ../bolum-16-veri/saklama-ortam.yml up -d
```

Collector, ek dosyadaki süreleri okudu ve var olan tabloları değiştirmeye çalıştı, ama başaramadı:

```text
[seed] Table TTLs: logs=336h traces=168h metrics=2160h sessions=168h (default 720h)
[seed] reconcile: otel_logs -> TTL toDateTime(Timestamp) + toIntervalDay(14)
[seed] WARNING: reconcile: ALTER failed for otel_logs: code: 497, message: clickstack_ingest:
Not enough privileges. To execute this query, it's necessary to have the grant ALTER TTL ON otel.otel_logs
```

Bölüm 15'te Collector kullanıcısına yalnızca gereken yetkileri vermiştik. Bu özelliği kullanacaksanız `ALTER TTL` yetkisini de eklemeniz gerekiyor:

```sql
GRANT ALTER TTL ON otel.* TO clickstack_ingest;
```

Yetkiyi verip Collector'ı yeniden başlattığımızda uyarılar kayboldu ve bütün tablolar ortam değişkenlerindeki sürelere geldi. `RECONCILE` açıkken doğruluğun kaynağı ortam değişkenleridir.

Sonra tersini denedik. Yığını ek dosya olmadan, yani `RECONCILE` kapalıyken yeniden başlattık. Collector günlüğüne varsayılan süreyi yazdı (`logs=720h`), ama tablolara dokunmadı. Log'lar 14 günde, trace'ler 7 günde kaldı. Ardından `otel_logs`'un TTL'ini elle 10 güne çekip Collector'ı bir kez daha yeniden başlattık. TTL yine 10 günde kaldı. Collector, `ALTER TTL` yetkisi olduğu hâlde, `RECONCILE` açık değilse var olan tablolara dokunmuyor.

Hangisini seçmeli? Saklama sürelerinin Compose dosyasında, yani kaynak kontrolünde durması büyük bir avantaj. Kimin neyi ne zaman değiştirdiği görünür. Elle `ALTER TABLE` ise all-in-one kurulumlarda ve tek seferlik değişikliklerde pratik. İkisini karıştırmayın. `RECONCILE` açıkken elle yaptığınız değişiklik, Collector'ın bir sonraki açılışında geri alınır.

## 16.9 Sorgu yükünü kim üretiyor?

Optimizasyona başlamadan önce yükün nereden geldiğini bilmek gerekir. ClickStack, ClickHouse'a gönderdiği her sorguyu işaretliyor: Sorgu kimliği `hdx-` ile başlıyor, `log_comment` alanında da sorgunun hangi ekrandan geldiği yazıyor. `04-sorgu-yuku.sql` bunları ekrana göre grupluyor:

```sql
SELECT JSONExtractString(log_comment, 'surface') AS ekran,
       count() AS sorgu,
       formatReadableSize(sum(read_bytes)) AS okunan,
       round(avg(query_duration_ms)) AS ort_ms,
       max(query_duration_ms) AS en_uzun_ms
FROM system.query_log
WHERE type = 'QueryFinish' AND startsWith(query_id, 'hdx-')
GROUP BY ekran ORDER BY sum(read_bytes) DESC
```

Kitap boyunca kullandığımız kurulumdaki sonuç:

```text
    ┌─ekran─────────────┬─sorgu─┬─okunan─────┬─ort_ms─┬─en_uzun_ms─┐
 1. │ metadata          │  6369 │ 6.05 GiB   │     10 │         54 │
 2. │                   │  1329 │ 474.16 MiB │      1 │         23 │
 3. │ search            │  1945 │ 293.61 MiB │      4 │         26 │
 4. │ session-replay    │   102 │ 101.35 MiB │     10 │         77 │
 5. │ dashboard         │   216 │ 92.08 MiB  │      8 │         51 │
 6. │ service-dashboard │    30 │ 65.37 MiB  │     11 │         21 │
 7. │ chart-explorer    │    88 │ 24.56 MiB  │      5 │         22 │
 8. │ alert             │   466 │ 20.88 MiB  │      3 │         14 │
 ...
```

Okunan verinin büyük kısmı `metadata` sorgularından geliyor. Bunlar arayüzün filtre panelini, alan listelerini ve öneri kutularını dolduran sorgular. En çok okuyan tek sorgu kalıbı, `musteri.id` attribute'unun en sık değerlerini hesaplayan bir öneri sorgusuydu. Tek başına 5 GiB okumuştu. Alarmlar ise en sık çalışan ama en az okuyan grup. Her dakika çalışıyorlar ama yalnızca son bir dakikaya bakıyorlar.

> **Not:** Buradaki `okunan` sütunu `read_bytes`'tır. 16.4'te gördüğümüz gibi harita sütunlarında asıl disk maliyetini eksik gösterebilir. Ekranları birbiriyle karşılaştırmak için yeterli. Tek bir sorguyu incelerken `ProfileEvents['ReadCompressedBytes']` değerine de bakın.

Kendi sisteminizde bu sorguyu düzenli çalıştırın, en çok yükü getiren ekranı bulup optimizasyona oradan başlayın.

## 16.10 Kapasite hesabı

Ne kadar disk gerekecek? Kabaca şöyle hesaplanır:

```text
disk = günlük satır sayısı × satır başına bayt (veri + indeks) × saklama süresi (gün)
```

Satır başına baytı tahmin etmeyin, ölçün. Bir hafta boyunca gerçek veri toplayıp `system.parts` tablosundan hesaplayın:

```sql
SELECT table,
       round(sum(data_compressed_bytes) / sum(rows)) AS veri_bayt_satir,
       round(sum(secondary_indices_compressed_bytes) / sum(rows)) AS indeks_bayt_satir
FROM system.parts WHERE active AND database = 'default'
GROUP BY table
```

Sentetik deneme tablomuzda bir satır, veri ve indeksiyle birlikte yaklaşık 78 bayt tutuyordu (38 bayt veri, 40 bayt indeks). Bu oranla günde 10 milyon log satırı üreten bir sistem, 14 günlük saklamada yaklaşık 11 GB disk ister. Bu sayı yalnızca bir örnek. Sizin log'larınız daha uzun, attribute'larınız daha çok ya da daha az olabilir. Ölçtüğünüz değere en az yüzde 50 pay ekleyin. ClickHouse birleştirme ve mutation sırasında geçici olarak ek alan kullanır ve disk tamamen dolduğunda yazma durur.

## 16.11 En ucuz veri, hiç yazılmayandır

Bu bölümdeki tekniklerin çoğu, ClickHouse'a ulaşmış veriyi daha verimli saklamakla ilgili. Daha etkili olan, gereksiz veriyi hiç göndermemektir. Bölüm 9'da PostgreSQL'in sağlık kontrolünden gelen bağlantı log'larını ajanda eleyerek kayıtların yarıya yakınını hiç depolamadan atmıştık. Sağlık kontrolü istekleri, `DEBUG` seviyesindeki log'lar ve her saniye tekrar eden "her şey yolunda" mesajları da iyi adaylardır.

Trace'lerde ise **örnekleme** (sampling) kullanılır: Bütün istekleri değil, örneğin yüzde 10'unu kaydetmek. Örnekleme, hata içeren ya da yavaş trace'leri kaçırmamak için dikkatle kurulmalıdır. Bu konu OpenTelemetry'nin kendi belgelerinde ayrıntılı anlatılıyor.

## Temizlik

Deneme veritabanını silin. Gerçek tablodaki `OdemeYontemi` sütunu ve yeni saklama süreleri kalabilir, sonraki bölümleri etkilemez.

```bash
../bolum-05-clickhouse/sorgu.sh "DROP DATABASE IF EXISTS kitap_deneme"
```

Bölüm 15'teki Compose kurulumunu bu bölüm için açtıysanız kapatın:

```bash
cd ../bolum-15-compose
docker compose -f docker-compose.yml -f ../bolum-16-veri/saklama-ortam.yml down
```

## Özet

- Kitaptaki verimizde log'lar 16, trace'ler 9, metrikler 70 ile 208 kat sıkıştı. Rastgele kimlikler taşıyan trace'ler en az sıkışan sinyal.
- Saklama süresini değiştirmeden önce `BACKUP` ile yedek alın ve yedeği geri yükleyerek deneyin. Yedeği verinin durduğu diskte tutmayın.
- Sorgu maliyetini ölçerken yalnızca `read_bytes`'a bakmayın. Harita sütunlarında asıl maliyeti `ReadCompressedBytes` gösteriyor: Tek bir anahtar için bütün harita diskten okunuyor.
- Attribute'a göre filtreleme `LogAttributeItems` metin indeksi sayesinde zaten çok hızlı. Gruplama ve grafiklerde sık kullanılan attribute'ları materyalize sütunlara çıkarın. Ölçümümüzde diskten okunan veri 120 kattan fazla azaldı. 2.49.0'da arayüzde sütunun adını doğrudan yazmanız gerekiyor.
- Metin indeksleri bedava değil. Deneme tablomuzda attribute indeksi haritanın kendisinden büyüktü. Her satırda farklı olan attribute'lar indeksi büyütür.
- Her ClickStack tablosunun TTL ifadesi kendi zaman sütununu kullanır. Belgelerdeki `TimestampTime` örneği `otel_logs` için hatalı. Önce `SHOW CREATE TABLE` ile bakın.
- `ttl_only_drop_parts = 1` nedeniyle veri, saklama süresinden bir güne kadar daha uzun kalabilir.
- Yeni kurulumlarda saklama süreleri Collector'ın ortam değişkenleriyle belirlenir. Var olan tablolara uygulamak için `RECONCILE` açılmalı ve Collector kullanıcısına `ALTER TTL` yetkisi verilmelidir.
- Optimizasyondan önce `system.query_log` ile yükün kaynağını bulun. Kapasiteyi tahmin etmeyin, ölçün.

## Kendinizi sınayın

1. Trace'ler neden log'lardan ve metriklerden daha az sıkışır?
2. `LogAttributes['bolge']` ile gruplama yapan bir sorgunun `read_bytes` değeri küçük görünüyor, ama sorgu yavaş. `ReadCompressedBytes` değerine bakınca ne görmeyi beklersiniz? Neden?
3. `LogAttributes.bolge:"izmir"` filtresi hızlı çalışıyor, ama bölgelere göre gruplanmış bir grafik yavaş. Neden? Ne yapardınız? Yaptıktan sonra grafiğin **Group By** alanına ne yazardınız?
4. Bir ekip arkadaşınız belgelerdeki örneği kopyalayıp `ALTER TABLE default.otel_logs MODIFY TTL TimestampTime + toIntervalDay(7)` çalıştırdı ve hata aldı. Neden? Doğru komut ne?
5. Log'ların saklama süresi 14 gün. Bugün 20 Aralık 10:00. 6 Aralık'ın log'ları neden hâlâ duruyor olabilir?
6. Bir servis her log satırına benzersiz bir `istek.id` attribute'u ekliyor ve kimse bu değere göre arama yapmıyor. Bunun maliyeti nedir? Ne önerirsiniz?
