# Bölüm 5 — ClickHouse'a Giriş

ClickStack'in arayüzü güzel ve kullanışlı, ama aradığınız her şey ekranda hazır bir düğme olarak bulunmayacak. Bir gün "geçen hafta en çok hangi müşteri hata aldı?" gibi bir soru soracaksınız ve cevabı bir SQL sorgusunda bulacaksınız. Arayüzün kendisi de yaptığınız her aramayı, çizdiğiniz her grafiği arka planda bir SQL sorgusuna çevirir. Bu yüzden ClickHouse'u tanımak, ClickStack'i iyi kullanmanın ön koşuludur.

Bu bölüm bir ClickHouse kitabının yerini tutmaz. Gözlemlenebilirlik verisiyle çalışırken gerçekten işinize yarayacak kadarını, kendi verimiz üzerinde göstereceğiz.

**Bu bölümde:**

- Kitabın geri kalanında kullanacağımız **Demo Mağaza** veri setini üretmeyi,
- ClickHouse'a bağlanmanın üç yolunu,
- Log ve trace tablolarında sorgu yazmayı: gruplama, zaman aralıkları, yüzdelikler, Map sütunları,
- Sütun tabanlı depolamanın ne kadar veri okuttuğunu ölçmeyi,
- MergeTree motorunu: parçalar, sıralama anahtarı ve birincil indeksi,
- Bölümleme (partition) ve TTL ile verinin yaşam süresini,
- ClickStack tablolarının nasıl tasarlandığını öğreneceksiniz.

**Örnek klasörleri:** `ornekler/ortak/demo-magaza/` ve `ornekler/bolum-05-clickhouse/`

| Dosya | Ne yapar? |
|---|---|
| `ortak/demo-magaza/uret.sh` | Demo Mağaza veri setini üretip ClickStack'e gönderir |
| `bolum-05-clickhouse/sorgu.sh` | Bir `.sql` dosyasını ya da tek bir sorguyu ClickHouse'ta çalıştırır |
| `bolum-05-clickhouse/http-sorgu.sh` | HTTP arayüzü üzerinden sorgu gönderir |
| `bolum-05-clickhouse/01-...07-*.sql` | Bu bölümdeki sorgular, sırasıyla |
| `bolum-05-clickhouse/04-sutun-tabanli-okuma.sh` | Üç sorgunun okuduğu veri miktarını ölçer |

## 5.1 Demo Mağaza veri seti

Şimdiye kadar elle yazdığımız birkaç log ve `telemetrygen`'in ürettiği tekdüze kayıtlarla çalıştık. Sorgu yazmayı, grafik çizmeyi ve sorun avlamayı öğrenmek için daha gerçekçi bir veriye ihtiyacımız var. Bunun için küçük bir veri üreteci yazdık: **Demo Mağaza**.

Demo Mağaza kurgusal bir e-ticaret sitesidir ve dört servisten oluşur:

```mermaid
flowchart LR
    K[Kullanıcı] --> W[magaza-web]
    W --> C[katalog-api]
    W --> S[sepet-api]
    W --> O[odeme-api]
    C --> PG[(PostgreSQL)]
    C --> R[(Redis)]
    S --> R
    O --> P[Ödeme sağlayıcısı]
```

Üreteç, son bir saate yayılmış 12.000 kullanıcı isteği üretir. Her istek için gerçek bir uygulamanın göndereceği span'leri ve log'ları oluşturur: `magaza-web`'in kök span'i, arka servislere yapılan çağrılar, veritabanı ve önbellek sorguları, ödeme sağlayıcısına giden istekler. Kök span'lere müşteri numarası, ülke, platform (web, iOS, Android) ve bazen bir kampanya kodu eklenir.

Verinin içinde bir de **hikâye** var. Yirmi beş dakika önce `odeme-api` servisinin yeni bir sürümü (1.9.0) devreye alınmış. Bu sürümde ödeme sağlayıcısına yapılan çağrılar yavaşlıyor ve bir kısmı hata veriyor. On dakika sonra ekip eski sürüme (1.8.1) geri dönüyor ve sorun bitiyor. Bu kitabın ilerleyen bölümlerinde, bu arızayı bilmiyormuş gibi davranıp ClickStack'in araçlarıyla izini süreceğiz. Bu bölümde ise SQL ile ilk ipuçlarını bulacağız.

> **Not:** Demo Mağaza gerçek bir uygulama değildir, gerçek bir uygulamanın göndereceği telemetrinin bir benzetimidir. Gerçek uygulamaları OpenTelemetry SDK'larıyla enstrümante etmeyi Bölüm 6 ve 7'de göreceğiz. Burada amacımız, öğrenirken üzerinde çalışabileceğimiz zengin ve tekrarlanabilir bir veri setine sahip olmak.

Üreteç Python ile yazıldı ama bilgisayarınıza Python kurmanız gerekmiyor: `uret.sh` onu resmî Python imajının içinde çalıştırır. ClickStack'e de Bölüm 3'te oluşturduğumuz `clickstack-ag` ağı üzerinden, `clickstack` adıyla ulaşır.

```bash
cd ornekler/ortak/demo-magaza
export CLICKSTACK_API_KEY=<Ingestion API key>
./uret.sh
```

```text
   12000/12000 istek gönderildi
Bitti: 12000 istek, 49056 span, 14271 log, 82 hatalı istek (son 60 dakikaya yayıldı).
```

Üreteç rastgele sayılar kullanır ama her seferinde aynı başlangıç değeriyle (seed). Bu yüzden siz de **aynı sayıları** göreceksiniz: 12.000 istek, 49.056 span, 14.271 log. Yalnızca zaman damgaları, üreteci çalıştırdığınız ana göre değişir. Bu bölümdeki sorguların çıktılarında da sayılar sizinkiyle aynı, saatler farklı olacak.

> **İpucu:** Demo verisi "son bir saat" için üretildiği için, arayüzde zaman aralığı olarak son bir saati seçtiğinizde hepsini görürsünüz. Birkaç saat sonra verinin "eskidiğini" fark ederseniz üreteci yeniden çalıştırmanız yeterli. Eski veriler silinmez, yenileri onların yanına eklenir. ClickStack'in varsayılan saklama süresi 30 gün olduğu için bu deneme verisi 30 gün sonra kendiliğinden silinir.

## 5.2 ClickHouse'a bağlanmak

ClickHouse'a bağlanmanın birçok yolu var. Biz üçünü kullanacağız.

### 1. clickhouse-client

ClickHouse'un kendi komut satırı istemcisi, ClickStack container'ının içinde hazır duruyor. Bölüm 3'te kullandığımız yol buydu:

```bash
docker exec -it clickstack clickhouse-client
```

```text
ClickHouse client version 26.10.3.7 (official build).
Connecting to localhost:9000 as user default.
Connected to ClickHouse server version 26.10.3.

98e44343d4f4 :)
```

Karşınıza `:)` ile biten bir istem gelir. Başındaki `98e44343d4f4` container'ın kimliğidir, sizde farklı olacak. Bağlantı mesajlarından sonra bir `Warnings:` bölümü de görebilirsiniz. Bizim makinemizde Linux çekirdeğinin bir ölçüm ayarıyla ilgili bir uyarı çıktı. Bu uyarılar öğrenme ortamında zararsızdır. Sorgunuzu yazıp `Enter`'a basın. Sorgular noktalı virgülle bitmese de çalışır. Çıkmak için `exit` yazın ya da `Ctrl+D`'ye basın.

Burada parola sormadan bağlanabildik, çünkü `default` kullanıcısı **yalnızca container'ın içinden** (`127.0.0.1` ve `::1`) bağlanabilecek şekilde ayarlanmış. Bunu container'daki `/etc/clickhouse-server/users.d/default-user.xml` dosyasında görebilirsiniz.

Bu bölümdeki sorguları tek tek yazmak yerine `sorgu.sh` ile çalıştırabilirsiniz. Betik bir `.sql` dosyası ya da tırnak içinde bir sorgu alır ve sonucu tablo biçiminde gösterir:

```bash
cd ornekler/bolum-05-clickhouse
./sorgu.sh "SELECT timezone(), now()"
```

```text
   ┌─timezone()─┬───────────────now()─┐
1. │ UTC        │ 2026-12-20 22:49:38 │
   └────────────┴─────────────────────┘
```

Bu çıktı önemli bir şey söylüyor: **ClickHouse sunucusu UTC saat dilimiyle çalışıyor.** Sorgu sonuçlarında gördüğünüz bütün saatler UTC'dir. Türkiye saatiyle (UTC+3) karşılaştırırken üç saat eklemeyi unutmayın.

### 2. HTTP arayüzü

ClickHouse, 8123 portunda bir HTTP arayüzü sunar. Sorguyu bir HTTP isteğinin gövdesine yazarsınız, sonucu cevapta alırsınız. Bu yol, ClickHouse'a programlardan ulaşmanın en basit yoludur. ClickStack arayüzü de ClickHouse'la bu yoldan konuşur: **Team settings → Connections** altındaki bağlantının adresi `http://localhost:8123`'tür.

Bu arayüzü dışarıdan kullanırken `default` kullanıcısı işe yaramaz, çünkü o yalnızca container'ın içinden bağlanabilir. Bölüm 3'te uyardığımız `api` kullanıcısını kullanacağız:

```bash
./http-sorgu.sh
```

```text
{"ServiceName":"magaza-web","adet":12000}
{"ServiceName":"odeme-api","adet":1215}
{"ServiceName":"katalog-api","adet":1056}
{"ServiceName":"sepet","adet":102}
{"ServiceName":"vitrin","adet":102}
{"ServiceName":"odeme","adet":102}
{"ServiceName":"ilk-servisim","adet":3}
{"ServiceName":"siparis-servisi","adet":1}
```

Betiğin içinde tek bir `curl` komutu var:

```bash
curl -sS -u api:api 'http://localhost:8123/' --data-binary "SELECT ... FORMAT JSONEachRow"
```

Sorgunun sonundaki `FORMAT JSONEachRow`, sonucun her satırı ayrı bir JSON nesnesi olacak şekilde dönmesini sağlar. ClickHouse onlarca çıktı biçimini destekler: `CSV`, `TabSeparated`, `JSON`, `Parquet`, `PrettyCompact` ve daha fazlası. Betiğe kendi sorgunuzu da verebilirsiniz:

```bash
./http-sorgu.sh "SELECT ServiceName, count() FROM otel_logs GROUP BY 1 ORDER BY 2 DESC FORMAT CSV"
```

```text
"magaza-web",12000
"odeme-api",1215
"katalog-api",1056
...
```

`GROUP BY 1`, "SELECT listesindeki birinci ifadeye göre grupla" demektir. Uzun ifadeleri tekrar yazmamak için pratik bir kısaltmadır.

> **Dikkat:** `api`/`api` kullanıcı adı ve parolası ClickStack imajında herkesçe bilinen sabit değerlerdir. Bölüm 3'te portları `127.0.0.1`'e bağladığımız için bu kullanıcıya yalnızca sizin bilgisayarınızdan ulaşılabilir. Bu kullanıcıyı bir uygulamada ya da paylaşılan bir sunucuda kullanmayın. Üretim kurulumlarında kullanıcıları nasıl yöneteceğimizi Bölüm 15 ve 19'da göreceğiz.

### 3. Play: tarayıcıdaki sorgu ekranı

ClickHouse'un HTTP arayüzü, tarayıcıda çalışan küçük bir sorgu ekranıyla birlikte gelir. [http://localhost:8123/play](http://localhost:8123/play) adresini açın.

Sayfayı ilk açtığınızda sağ üstte bir bağlantı paneli görünür. Adres `http://localhost:8123` olarak kalsın. Kullanıcı adına `api`, parolaya `api` yazın. Paneli sağ üstteki anahtar simgesiyle açıp kapatabilirsiniz.

![Play bağlantı paneli: adres, kullanıcı adı ve parola](gorseller/bolum-05/02-play-baglanti.png)

Sorgunuzu büyük kutuya yazın ve **Run** düğmesine basın (ya da `Ctrl+Enter`):

![ClickHouse Play: sorgu ve sonuç tablosu](gorseller/bolum-05/01-play-arayuzu.png)

Sonuç tablosunun hemen üstündeki satıra dikkat edin: `Read 8.19 K rows, 74.06 KB`. ClickHouse her sorguda kaç satır ve ne kadar veri okuduğunu söyler. Birazdan bu sayıların neden bu kadar küçük olduğunu göreceğiz.

Ekrandaki sorgu, bu bölümün ilerleyen kısmında yazacağımız bir sorgunun ta kendisi. Sonuç da şimdiden bir ipucu veriyor: `odeme-api`'nin 1.9.0 sürümünde bir sorun var.

## 5.3 İlk sorgular

ClickHouse standart SQL konuşur. `SELECT`, `WHERE`, `GROUP BY`, `ORDER BY` ve `LIMIT` bildiğiniz gibi çalışır. Bunlara gözlemlenebilirlik verisiyle çalışırken çok işe yarayan birkaç fonksiyon ekler.

İlk dosyadaki iki sorguya bakalım:

```sql
-- Son 5 log kaydı
SELECT Timestamp, ServiceName, SeverityText, Body
FROM otel_logs
WHERE ServiceName = 'magaza-web'
ORDER BY Timestamp DESC
LIMIT 5;

-- Servis ve seviyeye göre log sayıları
SELECT ServiceName, SeverityText, count() AS adet
FROM otel_logs
WHERE ResourceAttributes['deployment.environment.name'] = 'uretim'
GROUP BY ServiceName, SeverityText
ORDER BY ServiceName, SeverityText;
```

```bash
./sorgu.sh 01-ilk-sorgular.sql
```

```text
   ┌─────────────────────Timestamp─┬─ServiceName─┬─SeverityText─┬─Body─────────────────────┐
1. │ 2026-12-20 22:48:10.837242189 │ magaza-web  │ info         │ GET /urunler/449 200 8ms │
2. │ 2026-12-20 22:48:10.685123301 │ magaza-web  │ info         │ GET /urunler 200 27ms    │
3. │ 2026-12-20 22:48:10.299527346 │ magaza-web  │ info         │ POST /odeme 201 595ms    │
4. │ 2026-12-20 22:48:10.274847412 │ magaza-web  │ info         │ GET /urunler 200 39ms    │
5. │ 2026-12-20 22:48:09.901073207 │ magaza-web  │ info         │ POST /sepet 201 9ms      │
   └───────────────────────────────┴─────────────┴──────────────┴──────────────────────────┘
   ┌─ServiceName─┬─SeverityText─┬──adet─┐
1. │ katalog-api │ warn         │  1056 │
2. │ magaza-web  │ error        │    82 │
3. │ magaza-web  │ info         │ 11918 │
4. │ odeme-api   │ error        │    82 │
5. │ odeme-api   │ info         │  1133 │
   └─────────────┴──────────────┴───────┘
```

Birkaç ayrıntı:

- `count()` satır sayar. ClickHouse'ta parantezlerin içi boş kalabilir; `count(*)` da çalışır.
- `Timestamp` sütunu nanosaniye hassasiyetindedir: `22:48:10.837242189`. Saniyenin milyarda biri.
- İkinci sorgu, demo verisini önceki bölümlerde gönderdiğimiz kayıtlardan ayırmak için `deployment.environment.name` resource attribute'unu kullanıyor. Demo Mağaza bütün kayıtlarına `uretim` değerini yazar. Köşeli parantezli `ResourceAttributes['...']` yazımını 5.5'te açıklayacağız.
- `magaza-web` 82 hata log'u yazmış, `odeme-api` de 82. Bu bir tesadüf değil: Ödeme hata verdiğinde `odeme-api` hatayı log'lar, `magaza-web` de kullanıcıya 502 döndüğü için kendi hata log'unu yazar. Aynı olayın iki servisteki izi.

## 5.4 Zaman ve yüzdelikler

Gözlemlenebilirlikte sorduğumuz soruların çoğu zamanla ilgilidir: "Ne zaman başladı? Ne zaman bitti? Önceki saatle karşılaştırınca nasıl?" Bunun için veriyi zaman aralıklarına bölmemiz gerekir.

```sql
-- odeme-api'nin beş dakikalık dilimlerde istek sayısı, hata sayısı ve yavaşlık ölçüleri
SELECT
    toStartOfFiveMinutes(Timestamp)              AS zaman,
    count()                                      AS istek,
    countIf(StatusCode = 'Error')                AS hata,
    round(avg(Duration) / 1e6)                   AS ort_ms,
    round(quantile(0.95)(Duration) / 1e6)        AS p95_ms
FROM otel_traces
WHERE ServiceName = 'odeme-api' AND SpanKind = 'Server'
GROUP BY zaman
ORDER BY zaman;
```

```bash
./sorgu.sh 02-zaman-ve-yuzdelik.sql
```

```text
    ┌───────────────zaman─┬─istek─┬─hata─┬─ort_ms─┬─p95_ms─┐
 1. │ 2026-12-20 21:45:00 │    42 │    2 │    240 │    384 │
 2. │ 2026-12-20 21:50:00 │   102 │    3 │    240 │    405 │
 3. │ 2026-12-20 21:55:00 │    97 │    4 │    257 │    447 │
 4. │ 2026-12-20 22:00:00 │    90 │    0 │    256 │    435 │
 5. │ 2026-12-20 22:05:00 │    88 │    1 │    231 │    426 │
 6. │ 2026-12-20 22:10:00 │    96 │    2 │    262 │    498 │
 7. │ 2026-12-20 22:15:00 │   110 │    5 │    240 │    421 │
 8. │ 2026-12-20 22:20:00 │   107 │   15 │    754 │   2601 │
 9. │ 2026-12-20 22:25:00 │    98 │   25 │   1751 │   5004 │
10. │ 2026-12-20 22:30:00 │   113 │   22 │   1160 │   2924 │
11. │ 2026-12-20 22:35:00 │   104 │    1 │    238 │    402 │
12. │ 2026-12-20 22:40:00 │   109 │    1 │    241 │    430 │
13. │ 2026-12-20 22:45:00 │    59 │    1 │    243 │    418 │
    └─────────────────────┴───────┴──────┴────────┴────────┘
```

Tabloyu yukarıdan aşağı okuyun. Ortalama süre yarım saat boyunca 240 ms civarında. Sonra 8. satırda 754 ms'ye, 9. satırda 1751 ms'ye fırlıyor ve 11. satırda eski hâline dönüyor. Hata sayısı da aynı dilimlerde artıyor. Arızanın başladığı ve bittiği zamanı tek bir sorguyla bulduk. (İlk ve son satırdaki istek sayılarının düşük olması normal: Bu iki dilim, üretecin kapsadığı bir saatlik aralığın kenarlarına denk geliyor ve tam beş dakika değil.)

Sorgudaki yeni parçalar:

- **`toStartOfFiveMinutes(Timestamp)`** her zaman damgasını içinde bulunduğu beş dakikalık dilimin başlangıcına yuvarlar. 22:27:13 → 22:25:00. Benzerleri: `toStartOfMinute`, `toStartOfHour`, `toStartOfDay` ve her aralık için `toStartOfInterval(Timestamp, INTERVAL 30 SECOND)`.
- **`countIf(koşul)`** yalnızca koşulu sağlayan satırları sayar. ClickHouse'ta birçok fonksiyonun `-If` ile biten bir türü vardır: `sumIf`, `avgIf` gibi.
- **`Duration`** span'in süresidir ve **nanosaniye** cinsinden saklanır. Milisaniyeye çevirmek için `1e6`'ya (bir milyon) bölüyoruz.
- **`quantile(0.95)(Duration)`** 95. yüzdeliği hesaplar. Bu fonksiyonun iki parantez çiftine dikkat edin: İlki parametre (0.95), ikincisi sütun.

### Ortalama neden yetmez?

95. yüzdelik (p95), "isteklerin yüzde 95'i bu süreden kısa sürdü" demektir. Gözlemlenebilirlikte ortalamadan daha çok kullanılır, çünkü ortalama yavaş istekleri gizler.

Bir benzetme: Bir bankada dokuz müşteri birer dakika, bir müşteri de kırk dakika beklemiş olsun. Ortalama bekleme süresi 4,9 dakikadır. Bu sayı ne dokuz mutlu müşteriyi ne de kırk dakika bekleyen birini anlatır. Oysa "müşterilerin yüzde 90'ı bir dakika ya da daha kısa bekledi, en yavaş yüzde 10'u kırk dakika bekledi" demek resmin tamamını verir.

Tablodaki 9. satıra bakın: Ortalama 1751 ms, p95 ise 5004 ms. Bu dilimdeki isteklerin yüzde 5'i beş saniye ya da daha uzun sürmüş. Beş saniye, ödeme sağlayıcısına yapılan çağrının zaman aşımı süresi. Yani bu istekler cevap alamadan kesilmiş. Ortalamaya bakan biri bunu göremezdi.

> **Not:** `quantile` fonksiyonu büyük veri setlerinde yüzdeliği **yaklaşık** hesaplar. Bunu, bütün değerleri sıralamak yerine onlardan alınan bir örneklem üzerinden yapar. Bu yöntem hızlıdır ve gözlemlenebilirlik için yeterince doğrudur. Kesin sonuç gereken durumlar için `quantileExact` vardır, ama daha fazla bellek kullanır.

## 5.5 Map sütunları

Bölüm 4'te, OpenTelemetry attribute'larının ClickHouse'ta `Map` türündeki sütunlarda saklandığını görmüştük: `ResourceAttributes`, `SpanAttributes`, `LogAttributes`. Bir Map, anahtar-değer çiftlerinden oluşan bir sözlüktür. İçindeki bir değere köşeli parantezle ulaşılır.

```sql
-- Map sütunundan değer okumak: hangi sürüm ne kadar yavaş?
SELECT
    ResourceAttributes['service.version']        AS surum,
    count()                                      AS istek,
    countIf(StatusCode = 'Error')                AS hata,
    round(quantile(0.95)(Duration) / 1e6)        AS p95_ms
FROM otel_traces
WHERE ServiceName = 'odeme-api' AND SpanKind = 'Server'
GROUP BY surum
ORDER BY surum;
```

```text
   ┌─surum─┬─istek─┬─hata─┬─p95_ms─┐
1. │ 1.8.1 │  1006 │   21 │    441 │
2. │ 1.9.0 │   209 │   61 │   5004 │
   └───────┴───────┴──────┴────────┘
```

Önceki sorgu bize arızanın **ne zaman** olduğunu söylemişti. Bu sorgu **neyle ilişkili** olduğunu söylüyor: 1.9.0 sürümü isteklerin yaklaşık yüzde 30'unda hata vermiş ve p95 süresi on bir kattan fazla artmış. İki sorguyla, sorunlu dağıtımı bulduk.

Bir attribute değeriyle hesap yapmak istediğinizde Bölüm 4'teki önemli ayrıntı devreye girer: Map'teki **bütün değerler metindir**. `odeme.tutar` sayı olarak gönderilmiş olsa da `'1411.25'` gibi bir metin olarak saklanır. Toplamak için önce sayıya çevirmeniz gerekir:

```sql
SELECT
    SpanAttributes['odeme.yontemi']                            AS yontem,
    count()                                                    AS odeme,
    round(sum(toFloat64OrZero(SpanAttributes['odeme.tutar']))) AS toplam_tl
FROM otel_traces
WHERE ServiceName = 'odeme-api' AND SpanKind = 'Server' AND StatusCode != 'Error'
GROUP BY yontem
ORDER BY toplam_tl DESC;
```

```bash
./sorgu.sh 03-map-sutunlari.sql
```

```text
   ┌─yontem───────┬─odeme─┬─toplam_tl─┐
1. │ kredi-karti  │   847 │   1057330 │ -- 1.06 million
2. │ havale       │   174 │    228932 │
3. │ kapida-odeme │   112 │    145517 │
   └──────────────┴───────┴───────────┘
```

`toFloat64OrZero` metni ondalık sayıya çevirir, çeviremezse 0 döndürür. Benzerleri `toInt64OrZero` ve `toFloat64OrNull`'dur. Satırın sonundaki `-- 1.06 million` notunu ClickHouse istemcisi okumayı kolaylaştırmak için ekler, sorgunun bir parçası değildir.

> **İpucu:** Map'te olmayan bir anahtarı sorarsanız hata almazsınız, boş metin (`''`) alırsınız. Bir anahtarın var olup olmadığını kontrol etmek için `mapContains(SpanAttributes, 'kampanya.kodu')` kullanın. Bir Map'teki bütün anahtarları görmek için `mapKeys(SpanAttributes)` işinize yarar.

## 5.6 Sütun tabanlı depolama: Ölçelim

Bölüm 1'de ClickHouse'un verileri **sütun sütun** sakladığını, bu yüzden bir sorgunun yalnızca ihtiyaç duyduğu sütunları okuduğunu söylemiştik. Şimdi bunu ölçelim.

`04-sutun-tabanli-okuma.sh` betiği aynı tabloda üç sorgu çalıştırır:

- **A:** Tablodaki satırları sayar: `SELECT count() FROM otel_traces`
- **B:** Tek bir servisin ortalama süresini hesaplar: `SELECT avg(Duration) ... WHERE ServiceName = 'odeme-api'`
- **C:** Aynı servisin bütün sütunlarını okur: `SELECT * ... WHERE ServiceName = 'odeme-api'`

Sorguların sonuçlarını ekrana basmaz. Bunun yerine ClickHouse'un her sorguyu kaydettiği `system.query_log` tablosundan, her birinin ne kadar veri okuduğunu getirir:

```bash
./04-sutun-tabanli-okuma.sh
```

```text
   ┌─sorgu────────────┬─okunan_satir─┬─okunan_veri─┬─sure_ms─┐
1. │ A: count()       │            1 │ 16.00 B     │       0 │
2. │ B: avg(Duration) │         8192 │ 72.00 KiB   │       1 │
3. │ C: SELECT *      │         8192 │ 2.10 MiB    │       4 │
   └──────────────────┴──────────────┴─────────────┴─────────┘
```

Üç ilginç sonuç var:

1. **A sorgusu neredeyse hiç veri okumadı.** ClickHouse diskteki her veri parçasının kaç satır içerdiğini zaten biliyor. Filtresiz bir `count()` için veriye dokunmasına gerek yok.
2. **B ve C aynı sayıda satır okudu ama C yaklaşık 30 kat daha fazla veri okudu.** B yalnızca iki sütuna (`ServiceName` ve `Duration`) ihtiyaç duydu. C ise 20'den fazla sütunun hepsini, attribute Map'leri dahil okumak zorunda kaldı. Satır tabanlı bir veritabanında bu iki sorgu aşağı yukarı aynı miktarda veri okurdu.
3. **B ve C tablonun tamamını okumadı.** Tabloda 49 binden fazla satır var ama ikisi de yalnızca 8.192 satır okudu. Bunun sebebi bir sonraki bölümün konusu.

Buradan çıkan pratik ders basit: **`SELECT *` yazmayın.** Arayüzde log listesine sütun eklerken ya da kendi sorgularınızı yazarken, yalnızca ihtiyaç duyduğunuz sütunları seçin. Tablonuz büyüdükçe bu fark saniyeler ile dakikalar arasındaki fark olur.

## 5.7 MergeTree: ClickHouse'un çalışma prensibi

ClickStack'in bütün tabloları **MergeTree** adlı tablo motorunu kullanır. Adı nasıl çalıştığını özetliyor: Veriler parçalar hâlinde yazılır ve arka planda birleştirilir (merge). Bunu kendi küçük tablomuzla görelim.

### Parçalar ve birleştirme

```sql
CREATE TABLE kitap_deneme
(
    zaman  DateTime,
    servis LowCardinality(String),
    sure   UInt32
)
ENGINE = MergeTree
PARTITION BY toDate(zaman)
ORDER BY (servis, zaman);

-- Üç ayrı INSERT: her biri diskte ayrı bir parça oluşturur
INSERT INTO kitap_deneme VALUES ('2026-12-01 10:00:00', 'odeme', 120), ('2026-12-01 10:00:01', 'sepet', 8);
INSERT INTO kitap_deneme VALUES ('2026-12-01 10:00:02', 'odeme', 340);
INSERT INTO kitap_deneme VALUES ('2026-12-02 09:00:00', 'katalog', 15);
```

Ardından diskteki parçaları listeleyen, sonra birleştirmeyi elle tetikleyip yeniden listeleyen sorgular geliyor:

```bash
./sorgu.sh 06-parcalar-ve-birlesme.sql
```

```text
   ┌─partition──┬─name───────────┬─rows─┐
1. │ 2026-12-01 │ 20261201_1_1_0 │    2 │
2. │ 2026-12-01 │ 20261201_2_2_0 │    1 │
3. │ 2026-12-02 │ 20261202_3_3_0 │    1 │
   └────────────┴────────────────┴──────┘
   ┌─partition──┬─name───────────┬─rows─┐
1. │ 2026-12-01 │ 20261201_1_2_1 │    3 │
2. │ 2026-12-02 │ 20261202_3_3_1 │    1 │
   └────────────┴────────────────┴──────┘
```

Her `INSERT` diskte yeni bir **parça (part)** oluşturdu. Bir parça, kendi içinde sıralanmış ve sıkıştırılmış, değişmeyen bir veri dosyaları kümesidir. ClickHouse arka planda küçük parçaları birleştirip daha büyük parçalar yapar. Biz bunu beklemek yerine `OPTIMIZE TABLE ... FINAL` ile hemen yaptırdık. 1 Aralık'ın iki parçası tek parçada birleşti.

2 Aralık'ın parçası ise 1 Aralık'ınkilerle birleşmedi, çünkü iki tarih farklı **bölümlerde (partition)** duruyor. `PARTITION BY toDate(zaman)` her günü ayrı bir bölüme koyar. Parçalar yalnızca kendi bölümlerinin içinde birleşir.

Bu tasarımın bir sonucu var: ClickHouse **az sayıda büyük INSERT'i** sever, çok sayıda küçük INSERT'i sevmez. Her küçük INSERT yeni bir parça demektir ve parçalar birleştirilenden hızlı oluşursa sunucu zorlanır. Collector'ın verileri biriktirip toplu hâlde göndermesinin (Bölüm 3'te gördüğümüz birkaç saniyelik gecikmenin) sebebi budur.

> **Dikkat:** `OPTIMIZE TABLE ... FINAL` bütün bölümü yeniden yazar. Küçük bir deneme tablosunda zararsızdır, ama büyük bir üretim tablosunda saatlerce sürebilir ve diski yorar. Birleştirmeleri ClickHouse'a bırakın. Bu komutu yalnızca öğrenmek için kullandık.

### Sıralama anahtarı ve birincil indeks

`ORDER BY (servis, zaman)` satırların her parçanın içinde hangi sırayla saklanacağını belirler. Önce servise, servis aynıysa zamana göre. Buna **sıralama anahtarı** denir ve ClickHouse'taki en önemli tasarım kararıdır.

ClickHouse her parçadaki satırları **granül** adı verilen bloklara böler. ClickStack tablolarında bir granül 8.192 satırdır. Ardından her granülün ilk satırındaki sıralama anahtarı değerini küçük bir dosyaya yazar: **birincil indeks (primary index)**. Bu indeks her satırı değil, yalnızca her 8.192 satırdan birini gösterir. Bu yüzden ona **seyrek indeks (sparse index)** denir ve belleğe rahatça sığar.

Bir benzetme: Bir sözlüğün her sayfasının üst köşesinde o sayfadaki ilk kelime yazar. "Kelebek" kelimesini ararken bütün sözlüğü okumazsınız. Köşedeki kelimelere bakıp "kedi" ile "kemer" arasındaki sayfayı açarsınız. Birincil indeks, ClickHouse'un sayfa köşesindeki kelimelerdir. Granül de bir sayfadır.

`otel_traces` tablosunun sıralama anahtarı `(ServiceName, SpanName, toDateTime(Timestamp))`. Yani span'ler önce servise göre sıralı. `WHERE ServiceName = 'odeme-api'` dediğimizde ClickHouse, `odeme-api`'nin hangi granüllerde olduğunu indeksten bulur ve yalnızca onları okur. `EXPLAIN` ile bunu görebiliriz:

```sql
EXPLAIN indexes = 1
SELECT avg(Duration) FROM otel_traces WHERE ServiceName = 'odeme-api';
```

```bash
./sorgu.sh 05-birincil-indeks.sql
```

```text
    ┌─explain──────────────────────────────────────────────────────────┐
 1. │ Output: avg(Duration)                                            │
 ...
 7. │ └──ReadFromMergeTree (default.otel_traces)                       │
 ...
22. │         PrimaryKey                                               │
23. │           Keys:                                                  │
24. │             ServiceName                                          │
25. │           Condition: (ServiceName in ['odeme-api', 'odeme-api']) │
26. │           Parts: 1/1                                             │
27. │           Granules: 1/7                                          │
28. │           Search Algorithm: binary search                        │
    └──────────────────────────────────────────────────────────────────┘
```

`Granules: 1/7`: Tablo 7 granülden oluşuyor ve ClickHouse yalnızca 1 tanesini okuyacak. 5.6'daki "8.192 satır" sonucunun açıklaması bu: Bir granül.

Sizin çıktınızda parça ve granül sayıları farklı olabilir. Arka plandaki birleştirmelerin ne kadar ilerlediğine ve tabloya o ana kadar ne kadar veri yazıldığına bağlıdır. Önemli olan oran: Okunan granül sayısı toplamdan ne kadar küçükse sorgu o kadar hızlıdır.

> **Perde arkası:** Peki `otel_logs` tablosunun sıralama anahtarı ne? `(toStartOfFiveMinutes(Timestamp), ServiceName, Timestamp)`. Log tablosu önce zamana göre sıralanmış. Bunun sebebi, log aramalarının neredeyse her zaman bir zaman aralığıyla yapılması: "son 15 dakika", "dün 14:00 ile 15:00 arası". Trace tablosunda ise servis başta, çünkü trace sorguları çoğunlukla belirli bir servise odaklanır. Sıralama anahtarı, en sık sorulan soruya göre seçilir. Bölüm 16'da bu kararı kendi ihtiyaçlarınıza göre nasıl değiştirebileceğinizi konuşacağız.

## 5.8 Bölümleme ve TTL: Verinin ömrü

Gözlemlenebilirlik verisi bir nehir gibidir: Sürekli akar ve eskisinin değeri zamanla azalır. Üç ay önceki bir debug log'unu nadiren ararsınız. Bu yüzden her gözlemlenebilirlik sisteminin bir **saklama süresi (retention)** vardır.

ClickHouse'ta bu işi **TTL (time to live, yaşam süresi)** kuralı yapar. ClickStack'in bütün tablolarında böyle bir kural tanımlı. Hepsini tek sorguyla görelim:

```bash
./sorgu.sh "SELECT name, extract(engine_full, 'TTL [^S]+') AS ttl FROM system.tables WHERE database = 'default' AND name LIKE 'otel%' AND engine = 'MergeTree'"
```

```text
   ┌─name───────────────────────────────┬─ttl────────────────────────────────────────────┐
1. │ otel_logs                          │ TTL toDateTime(Timestamp) + toIntervalDay(30)  │
2. │ otel_metrics_exponential_histogram │ TTL toDateTime(TimeUnix) + toIntervalDay(30)   │
3. │ otel_metrics_gauge                 │ TTL toDateTime(TimeUnix) + toIntervalDay(30)   │
4. │ otel_metrics_histogram             │ TTL toDateTime(TimeUnix) + toIntervalDay(30)   │
5. │ otel_metrics_sum                   │ TTL toDateTime(TimeUnix) + toIntervalDay(30)   │
6. │ otel_metrics_summary               │ TTL toDateTime(TimeUnix) + toIntervalDay(30)   │
7. │ otel_traces                        │ TTL toDate(Timestamp) + toIntervalDay(30)      │
   └────────────────────────────────────┴────────────────────────────────────────────────┘
```

Hepsinde aynı kural: **Zaman damgasından 30 gün sonra sil.** Bölüm 4'te zaman damgası olmayan bir log'un 1970'e yazılıp hemen silindiğini görmüştük. O olayın arkasındaki kural buydu.

Bu kuralın verimli çalışmasını sağlayan şey bölümlemedir. ClickStack tabloları `PARTITION BY toDate(Timestamp)` ile her günü ayrı bir bölümde tutar ve `ttl_only_drop_parts = 1` ayarıyla çalışır. Bu ayar sayesinde ClickHouse eski satırları tek tek silmez. Bir parçanın içindeki bütün satırların süresi dolduğunda o parçayı **bütünüyle** atar. Bir dosyayı silmek, içinden satır ayıklamaktan çok daha ucuzdur.

TTL kuralının nasıl çalıştığını kendi tablomuzda görelim. `kitap_deneme` tablosundaki kayıtlar 1 ve 2 Aralık 2026 tarihli. Tabloya "7 günden eski satırları sil" kuralını ekleyelim:

```sql
SELECT count() AS once FROM kitap_deneme;

ALTER TABLE kitap_deneme MODIFY TTL zaman + INTERVAL 7 DAY;

SELECT count() AS sonra FROM kitap_deneme;

DROP TABLE kitap_deneme;
```

```bash
./sorgu.sh 07-ttl.sql
```

```text
   ┌─once─┐
1. │    4 │
   └──────┘
   ┌─sonra─┐
1. │     0 │
   └───────┘
```

Kural eklenir eklenmez dört satır da silindi, çünkü hepsi yedi günden eskiydi. ClickHouse yeni bir TTL kuralını varsayılan olarak tablodaki mevcut verilere de uygular (`materialize_ttl_after_modify` ayarı). Bu uygulama bir **mutation** (tablo değişikliği işlemi) olarak arka planda çalışır. Dört satırlık tablomuzda anında bitti, ama milyarlarca satırlık bir tabloda zaman alabilir. Son satırdaki `DROP TABLE` ile deneme tablosunu siliyoruz.

> **Dikkat:** TTL kuralını kısaltmak geri alınamaz bir işlemdir. Kural uygulandığında süresi dolan veriler kalıcı olarak silinir. ClickStack tablolarının saklama süresini değiştirmeyi Bölüm 16'da, önce yedek alarak ve adım adım yapacağız.

## 5.9 ClickStack tablolarının anatomisi

Artık bir ClickStack tablosunun tanımını okuyabilecek kadar şey biliyoruz. `otel_logs` tablosunun tanımını görelim:

```bash
./sorgu.sh "SHOW CREATE TABLE otel_logs FORMAT TSVRaw"
```

Çıktı uzun. Önemli kısımları seçtik:

```sql
CREATE TABLE default.otel_logs
(
    `Timestamp` DateTime64(9) CODEC(Delta(8), ZSTD(3)),
    `TraceId` String CODEC(ZSTD(3)),
    `SpanId` String CODEC(ZSTD(3)),
    `SeverityText` LowCardinality(String) CODEC(ZSTD(3)),
    `SeverityNumber` UInt8,
    `ServiceName` LowCardinality(String) CODEC(ZSTD(3)),
    `Body` String CODEC(ZSTD(3)),
    `ResourceAttributes` Map(LowCardinality(String), String) CODEC(ZSTD(3)),
    `LogAttributes` Map(LowCardinality(String), String) CODEC(ZSTD(3)),
    ...
    `__hdx_materialized_deployment.environment.name` LowCardinality(String)
        MATERIALIZED ResourceAttributes['deployment.environment.name'] CODEC(ZSTD(3)),
    ...
    INDEX idx_trace_id TraceId TYPE text(tokenizer = 'array') GRANULARITY 100000000,
    ...
    INDEX idx_lower_body lower(Body) TYPE text(tokenizer = 'splitByNonAlpha') GRANULARITY 100000000
)
ENGINE = MergeTree
PARTITION BY toDate(Timestamp)
ORDER BY (toStartOfFiveMinutes(Timestamp), ServiceName, Timestamp)
TTL toDateTime(Timestamp) + toIntervalDay(30)
SETTINGS index_granularity = 8192, ttl_only_drop_parts = 1, ...
```

Satır satır gidelim:

- **`DateTime64(9)`**: Nanosaniye hassasiyetinde zaman. Parantezdeki 9, virgülden sonraki basamak sayısıdır.
- **`LowCardinality(String)`**: Az sayıda farklı değeri olan metin sütunları için özel bir tür. Bölüm 1'de konuştuğumuz kardinaliteyi hatırlayın: `ServiceName` sütununda milyonlarca satır olabilir ama farklı değer sayısı belki on, belki yüz. ClickHouse bu tür sütunlarda her değeri bir kez bir sözlüğe yazar, satırlarda yalnızca sözlükteki sırasını tutar. Hem yer kazandırır hem sorguları hızlandırır. `SeverityText` ve `ServiceName` bunun tipik örnekleri. `Body` ise her satırda farklı olabileceği için düz `String`.
- **`CODEC(...)`**: Sütunun nasıl sıkıştırılacağı. `ZSTD(3)` genel amaçlı güçlü bir sıkıştırma algoritmasıdır. `Delta(8)` ise ardışık değerlerin farkını saklar. Zaman damgaları birbirine çok yakın olduğu için farkları küçük sayılardır ve küçük sayılar çok iyi sıkışır.
- **`Map(LowCardinality(String), String)`**: Attribute'ların saklandığı sözlük. Anahtarlar `LowCardinality` (anahtar adları sınırlı sayıdadır), değerler düz metin.
- **`MATERIALIZED`**: Bu sütun veri yazılırken başka bir ifadeden hesaplanır ve ayrı bir sütun olarak saklanır. ClickStack, `deployment.environment.name` ve Kubernetes attribute'ları gibi sık filtrelenen değerleri Map'in içinden çıkarıp kendi sütunlarına koyar. Map'ten bir değer okumak için bütün Map sütununu okumak gerekir, ayrı bir sütunu okumak ise çok daha ucuzdur. Bu tekniği Bölüm 16'da kendi attribute'larımıza uygulayacağız.
- **`INDEX ... TYPE text(...)`**: **Metin indeksleri (text index)**. Birincil indeks yalnızca sıralama anahtarındaki sütunlarda işe yarar. Bu ek indeksler ise log gövdesinde (`Body`) bir kelime aramak ya da belirli bir `TraceId`'yi bulmak gibi işlemleri hızlandırır. Bölüm 10'da arama yaparken bunlardan yararlanacağız.

### Ne kadar yer kaplıyor?

Son olarak demo verimizin diskte ne kadar yer kapladığına bakalım:

```bash
./sorgu.sh "SELECT table, sum(rows) AS satir, formatReadableSize(sum(data_uncompressed_bytes)) AS ham, formatReadableSize(sum(data_compressed_bytes)) AS sikistirilmis, round(sum(data_uncompressed_bytes) / sum(data_compressed_bytes), 1) AS oran FROM system.parts WHERE active AND database = 'default' AND table IN ('otel_logs', 'otel_traces') GROUP BY table"
```

```text
   ┌─table───────┬─satir─┬─ham───────┬─sikistirilmis─┬─oran─┐
1. │ otel_traces │ 49266 │ 13.41 MiB │ 1.83 MiB      │  7.3 │
2. │ otel_logs   │ 14581 │ 3.82 MiB  │ 546.17 KiB    │  7.2 │
   └─────────────┴───────┴───────────┴───────────────┴──────┘
```

Veri yaklaşık yedi kat sıkışmış. Bu, Bölüm 1'de belgelerden aktardığımız "en az 10 kat" iddiasının altında. Sebebini sütun bazında bakınca görmek kolay:

```bash
./sorgu.sh "SELECT name, formatReadableSize(data_uncompressed_bytes) AS ham, formatReadableSize(data_compressed_bytes) AS sikistirilmis, round(data_uncompressed_bytes / greatest(data_compressed_bytes, 1), 1) AS oran FROM system.columns WHERE database = 'default' AND table = 'otel_traces' ORDER BY data_compressed_bytes DESC LIMIT 7"
```

```text
   ┌─name───────────────┬─ham────────┬─sikistirilmis─┬───oran─┐
1. │ TraceId            │ 1.88 MiB   │ 686.72 KiB    │    2.8 │
2. │ SpanId             │ 1.13 MiB   │ 387.23 KiB    │      3 │
3. │ ParentSpanId       │ 966.34 KiB │ 291.69 KiB    │    3.3 │
4. │ Timestamp          │ 384.89 KiB │ 196.54 KiB    │      2 │
5. │ Duration           │ 384.89 KiB │ 182.97 KiB    │    2.1 │
6. │ SpanAttributes     │ 3.06 MiB   │ 122.89 KiB    │   25.5 │
7. │ ResourceAttributes │ 2.64 MiB   │ 1.81 KiB      │ 1492.3 │
   └────────────────────┴────────────┴───────────────┴────────┘
```

Sıkıştırılmış hâlde en çok yer kaplayan sütunlar `TraceId`, `SpanId` ve `ParentSpanId`. Bunlar tanımları gereği **rastgele** üretilen kimlikler ve rastgele veri sıkışmaz. `ResourceAttributes` ise 1492 kat sıkışmış, çünkü her satırda neredeyse aynı üç değer tekrar ediyor. Sıkıştırma oranı verinin kendisine bağlıdır: Tekrar eden değerler çok iyi, rastgele değerler kötü sıkışır. Demo verimizde span sayısı log sayısına göre yüksek ve log gövdeleri kısa olduğu için oran düşük çıktı. Gerçek log verisiyle yapacağımız ölçümü Bölüm 16'ya bırakıyoruz.

> **Not:** Bu tabloyu ürettiğimiz kurulumda parçalar birleştirilmiş durumdaydı. Siz sorguyu üreteci çalıştırdıktan hemen sonra çalıştırırsanız, henüz birleşmemiş küçük parçalar yüzünden oran biraz daha düşük çıkabilir.

## Özet

- **Demo Mağaza**, dört servisli kurgusal bir e-ticaret uygulamasının telemetrisini üretir. İçinde, sonraki bölümlerde izini süreceğimiz bir arıza var. Sabit bir başlangıç değeriyle çalıştığı için herkes aynı sayıları görür.
- ClickHouse'a **clickhouse-client** (container içinden, `default` kullanıcısı), **HTTP arayüzü** (8123) ve **Play** ekranı (`/play`) ile bağlanabilirsiniz. Dışarıdan bağlanırken imajla gelen `api` kullanıcısı kullanılır.
- ClickHouse sunucusu **UTC** ile çalışır.
- Zaman dilimleri için `toStartOfFiveMinutes` ve benzerleri, koşullu sayım için `countIf`, yüzdelik için `quantile(0.95)(...)` kullanılır. **p95**, ortalamanın gizlediği yavaş istekleri gösterir.
- `Duration` **nanosaniye** cinsindendir. Map değerleri **metindir**; hesap için `toFloat64OrZero` gibi fonksiyonlarla dönüştürülür.
- Sütun tabanlı depolama sayesinde sorgu yalnızca seçilen sütunları okur. **`SELECT *` yazmayın.**
- MergeTree veriyi **parçalar** hâlinde yazar ve arka planda birleştirir. **Sıralama anahtarı** ve **seyrek birincil indeks**, sorgunun yalnızca ilgili **granülleri** okumasını sağlar.
- ClickStack tabloları günlük **bölümlere** ayrılır ve **30 günlük TTL** ile eski veriyi parça parça siler.
- ClickStack tablo tasarımındaki önemli araçlar: `LowCardinality`, `CODEC`, `MATERIALIZED` sütunlar ve metin indeksleri.

## Kendinizi sınayın

1. ClickStack container'ının içinden `default` kullanıcısıyla parolasız bağlanabiliyoruz ama `http://localhost:8123` adresine `default` kullanıcısıyla bağlanamıyoruz. Neden?
2. Bir servisin ortalama yanıt süresi 200 ms, p95'i 3 saniye. Bu iki sayı birlikte ne anlatıyor?
3. `SpanAttributes['sepet.urun_sayisi']` değerlerinin toplamını hesaplamak istiyorsunuz. `sum(SpanAttributes['sepet.urun_sayisi'])` neden çalışmaz, yerine ne yazarsınız?
4. `otel_logs` tablosunda `WHERE ServiceName = 'odeme-api'` filtresi, `otel_traces` tablosundakiyle aynı ölçüde granül eler mi? Sıralama anahtarlarına bakarak cevaplayın.
5. ClickHouse'a her saniye tek satırlık bir `INSERT` göndermek neden kötü bir fikirdir?
