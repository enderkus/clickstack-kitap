# Bölüm 10 — Arama: Lucene, SQL ve Filtreler

Veri toplamak işin yarısı. Bir sorun çıktığında, milyonlarca kaydın arasından aradığınız birkaç satırı saniyeler içinde bulabilmeniz gerekir. ClickStack'te bu iş arama ekranında yapılır. Ekran ilk bakışta basittir: bir arama kutusu, bir zaman aralığı ve bir sonuç listesi. Ama arama kutusuna yazdığınız birkaç kelimenin nasıl yorumlandığını bilmezseniz, yanlış sonuçlarla doğru karar vermeye çalışırsınız.

Bu bölümde arama dilini sistematik olarak, her kuralı gerçek sayılarla sınayarak öğreneceğiz. Yol boyunca belgelerde yazmayan, ama Türkçe veriyle çalışan herkesin bilmesi gereken iki tuzakla karşılaşacağız.

**Bu bölümde:**

- Arama ekranının bölümlerini,
- Lucene sözdizimini: serbest metin, alanlar, mantıksal işleçler,
- Attribute'larda arama yapmayı,
- Sayısal karşılaştırmaların ve sürelerin inceliklerini,
- Türkçe karakterlerin aramayı nasıl etkilediğini,
- SQL modunu, sütunları ve kayıtlı aramaları,
- Arama kutusuna yazdıklarınızın hangi SQL'e çevrildiğini öğreneceksiniz.

**Örnek klasörü:** `ornekler/ortak/demo-magaza/`

| Dosya | Ne yapar? |
|---|---|
| `yenile.sh` | Eski Demo Mağaza verisini siler ve son 60 dakikaya yeniden üretir |

## 10.1 Hazırlık: Veriyi tazelemek

Bu bölümde Bölüm 5'te tanıştığımız Demo Mağaza verisini kullanacağız. O veri, üretildiği andan geriye doğru 60 dakikaya yayılmıştı. Aradan saatler geçtiyse artık "son bir saat" içinde değildir. Veriyi tazelemek için:

```bash
cd ornekler/ortak/demo-magaza
export CLICKSTACK_API_KEY=<Ingestion API key>
./yenile.sh
```

```text
Eski demo verisi silindi.
Bitti: 12000 istek, 49056 span, 14271 log, 82 hatalı istek (son 60 dakikaya yayıldı).
```

`yenile.sh`, Demo Mağaza servislerinin (`magaza-web`, `katalog-api`, `sepet-api`, `odeme-api`) eski kayıtlarını siler ve veriyi yeniden üretir. Üretici sabit bir tohumla çalıştığı için bu bölümdeki bütün sayılar sizin ekranınızda da aynı çıkacaktır.

Arama ekranında zaman aralığını **Last 3 hours** olarak seçin. Böylece verinin tamamı aralığın içinde kalır. Önceki bölümlerden kalan Kitapçı verileri de bu aralıkta görünebilir. Bu yüzden örneklerimizi, sayıları etkilemeyecek şekilde Demo Mağaza servisleriyle sınırladık.

## 10.2 Arama ekranının anatomisi

Sol menüden **Search**'e tıklayın ve kaynak olarak **Logs**'u seçin. Arama kutusuna şunu yazıp Enter'a basın:

```text
ServiceName:"odeme-api" SeverityText:error
```

![Arama ekranı: ödeme servisinin hata log'ları](gorseller/bolum-10/01-arama-ekrani.png)

Yukarıdan aşağıya:

1. **Kaynak seçici** (Logs): Hangi veri kaynağında aradığınızı belirler. Logs, Traces, Metrics ve Sessions kaynakları kurulumla birlikte gelir.
2. **Dil seçici** (Lucene) ve **arama kutusu**: Sorgunuzu yazdığınız yer. Dil seçiciden SQL'e de geçebilirsiniz.
3. **Zaman aralığı**: Sağdaki `UTC` etiketi, aralığın hangi saat diliminde gösterildiğini belirtir. Seçenekler arasında **Live Tail** de var. Bu modda ekran yeni gelen kayıtlarla kendiliğinden yenilenir. Aralığın kutusuna "yesterday" ya da "last monday at 5pm" gibi İngilizce ifadeler de yazabilirsiniz.
4. **Sonuç sayısı**: `82 results`. Yanında, ClickHouse'un bu sorgu için kaç satır taradığı ve ne kadar sürdüğü yazar.
5. **Histogram**: Sonuçların zamana dağılımı. Varsayılan olarak seviyeye göre renklendirilir (**Group by SeverityText**). Kırmızı çubukların, ekran görüntüsünde 11:47 ile 11:57 arasında, yoğunlaşmasına dikkat edin. Bu, Demo Mağaza'daki planlı arızanın penceresi. Sizin ekranınızda saatler farklı olacak, ama yoğunlaşma verinin sonundan 15 ile 25 dakika önceki aralıkta görünecek.
6. **Filtreler** (sol panel): Seçili aralıktaki alanları ve en sık görülen değerlerini listeler. Hangi servislerin, hangi seviyelerin ve hangi attribute'ların bulunduğunu bir bakışta görmenizi sağlar.
7. **Sonuç tablosu**: Bir satıra tıkladığınızda, Bölüm 3'te gördüğümüz ayrıntı paneli açılır. Panelin **Surrounding Context** sekmesi, o kaydın hemen öncesinde ve sonrasında gelen kayıtları gösterir. Bir hatanın öncesinde neler olduğunu görmek için çok kullanışlıdır.

82 sayısı tanıdık geliyor olmalı. Demo Mağaza'da 82 hatalı istek vardı ve her biri ödeme servisinde bir hata log'u üretti.

## 10.3 Lucene'in temelleri

ClickStack'in varsayılan arama dili **Lucene** sözdizimidir. Lucene, Elasticsearch ve benzeri araçlardan tanıyor olabileceğiniz bir arama dilidir. Aşağıdaki tablodaki her satırı arama kutusunda çalıştırdık. Sayılar, Demo Mağaza verisindeki gerçek sonuçlardır:

| Arama | Anlamı | Sonuç |
|---|---|---|
| `ServiceName:"odeme-api"` | Servis adı tam olarak `odeme-api` olan kayıtlar | 1.215 |
| `ServiceName:"odeme-api" SeverityText:error` | İki koşul birden. Boşluk, VE demektir. | 82 |
| `ServiceName:"odeme-api" AND SeverityText:error` | Aynısı, `AND` açıkça yazılmış | 82 |
| `ServiceName:"odeme-api" OR ServiceName:"katalog-api"` | İki servisten biri | 2.271 |
| `ServiceName:"odeme-api" -SeverityText:info` | `info` olmayanlar. `-` ve `NOT` aynı işi yapar. | 82 |
| `(ServiceName:"odeme-api" OR ServiceName:"katalog-api") AND SeverityText:warn` | Parantezle gruplama | 1.056 |
| `"zaman aşımı"` | Log gövdesinde bu ifade geçenler | 15 |
| `aşımı` | Log gövdesinde bu kelime geçenler | 15 |
| `Önbellekte` | Log gövdesinde bu kelime geçenler | 1.056 |

Üç kural özellikle önemli.

**Alan adı yazmazsanız log gövdesinde (Body) arama yapılır.** `"zaman aşımı"` gibi bir arama, ödeme sağlayıcısının zaman aşımına uğradığı 15 log'u buldu. Traces kaynağında aynı türden bir arama, span adında (SpanName) yapılır. Bu varsayılan sütun, kaynağın ayarlarında tanımlıdır.

**Serbest metin araması kelimenin tamamını arar.** `aşımı` araması "zaman aşımı" ifadesini buldu, çünkü "aşımı" log'da ayrı bir kelime. Ama `bellekte` araması, "Önbellekte" kelimesinin bir parçası olduğu hâlde **0** sonuç verdi. ClickStack serbest metni kelimelere bölüp kelime kelime eşleştirir. Kelimenin bir parçasını aramanın yolunu 10.6'da göreceğiz.

**Tırnak işareti anlamı değiştirir.** Bölüm 6'da bunu Kitapçı verisiyle görmüştük, şimdi tam kuralı yazalım:

- `ServiceName:odeme` "içerir" demektir ve büyük/küçük harfe duyarsızdır. `ServiceName:ODEME` de aynı sonuçları verir.
- `ServiceName:"odeme-api"` "tam olarak eşittir" demektir ve büyük/küçük harfe **duyarlıdır**. `ServiceName:"ODEME-API"` sıfır sonuç verdi.

Bu kural alan adı yazdığınız her yerde geçerlidir. Bu yüzden `Body:"zaman aşımı"` araması, beklenenin aksine **0** sonuç verdi. Bu arama "gövdesi tam olarak `zaman aşımı` olan log'lar" anlamına geliyor. Gövdede bir ifadeyi aramak istiyorsanız alan adını hiç yazmayın: `"zaman aşımı"`.

> **İpucu:** Arama kutusunun solundaki soru işareti simgesi (**Open syntax reference**) sözdizimi özetini açar. Bir arama yazdıktan sonra kutunun altında çıkan ipucu da, Bölüm 7'de gördüğümüz gibi, aramanızın nasıl yorumlandığını söyler: "'ServiceName' contains odeme" ya da "'ServiceName' is odeme-api".

## 10.4 Attribute'larda arama

Demo Mağaza'nın ödeme log'larında `odeme.yontemi` adlı bir attribute var: `kredi-karti`, `havale` ya da `kapida-odeme`. Havale ile yapılan ödemeleri bulmak için ilk akla gelen şudur:

```text
odeme.yontemi:havale
```

Sonuç: **0**. Attribute adının başına, hangi haritada durduğunu yazmak gerekiyor:

```text
LogAttributes.odeme.yontemi:havale
```

Sonuç: **185**. Kural şu:

| Attribute türü | Önek | Örnek |
|---|---|---|
| Log attribute'u | `LogAttributes.` | `LogAttributes.odeme.yontemi:havale` |
| Span attribute'u | `SpanAttributes.` | `SpanAttributes.musteri.ulke:"AZ"` |
| Resource attribute'u (her iki kaynakta) | `ResourceAttributes.` | `ResourceAttributes.service.version:"1.9.0"` |

Önekten sonraki kısım, attribute'un adının tamamıdır. Adın içindeki noktalar sorun yaratmaz.

Attribute'larda da tırnak kuralı geçerlidir. `LogAttributes.url.path:/urunler/42` araması **66** kayıt buldu, çünkü `/urunler/42`'nin yanında `/urunler/420`, `/urunler/421` gibi yolları da içeriyor. `LogAttributes.url.path:"/urunler/42"` ise yalnızca o ürünün **6** kaydını buldu.

Birkaç kullanışlı kalıp daha:

| Arama | Anlamı | Sonuç |
|---|---|---|
| `SpanAttributes.kampanya.kodu:*` | Bu attribute'u **olan** span'ler (Traces kaynağında) | 1.392 |
| `ResourceAttributes.service.version:"1.9.0"` | Arızalı sürümün log'ları | 209 |
| `ServiceName:"odeme-api" ResourceAttributes.service.version:"1.9.0" SeverityText:error` | Arızalı sürümün hata log'ları | 61 |
| `SpanAttributes.musteri.ulke:"AZ" SpanAttributes.app.platform:"ios"` | Azerbaycan'dan, iOS uygulamasıyla gelen istekler (Traces) | 144 |

209 ve 61 sayıları da tanıdık. Bölüm 5'te aynı soruyu SQL ile sormuş ve aynı sonuçları almıştık.

## 10.5 Sayılar, aralıklar ve süreler

Ödemelerden 2.000 TL'nin üzerinde olanları bulalım. Lucene'de karşılaştırma işleçleri var:

```text
ServiceName:"odeme-api" LogAttributes.odeme.tutar:>2000
```

Sonuç: **679**. Aynı soruyu SQL modunda, tutarı sayıya çevirerek soralım (SQL moduna 10.7'de geleceğiz):

```sql
ServiceName = 'odeme-api' AND toFloat64OrZero(LogAttributes['odeme.tutar']) > 2000
```

Sonuç: **235**. Hangisi doğru?

235 doğru. Bölüm 5'ten hatırlayın: Attribute değerleri `Map(String, String)` sütununda **metin** olarak saklanır. ClickStack `>2000` ifadesini `LogAttributes['odeme.tutar'] > '2000'` koşuluna çeviriyor (bunu 10.9'da göreceğiz). Bu bir **metin karşılaştırmasıdır**: Metinler sözlük sırasıyla, karakter karakter karşılaştırılır. Sözlükte "3" ile başlayan her kelime "2" ile başlayanlardan sonra geldiği için, `'350.40'` metni `'2000'`'den "büyük" sayılır. Bu yüzden 300 TL'lik bir ödeme de sonuçlara girdi. ClickHouse'ta iki karşılaştırmayı yan yana yaptığımızda aynı sayıları gördük:

```text
   ┌─metin_karsilastirma─┬─sayi_karsilastirma─┐
1. │                 679 │                235 │
   └─────────────────────┴────────────────────┘
```

İlginç olan, köşeli parantezli **aralık** sözdiziminin farklı davranması:

```text
ServiceName:"odeme-api" LogAttributes.odeme.tutar:[2000 TO 100000]
```

Sonuç: **235**, yani doğru. ClickStack aralık sözdizimini, değeri sayıya çevirerek karşılaştıran bir koşula dönüştürüyor (`toFloat64OrNull`).

> **Dikkat:** Attribute'larda sayısal karşılaştırma için `>`, `<`, `>=` ve `<=` kullanmayın. Bu işleçler değeri metin olarak karşılaştırır ve hiçbir uyarı vermeden yanlış sonuç döndürür. Bunun yerine köşeli parantezli aralık sözdizimini (`[2000 TO 100000]`) ya da SQL modunu kullanın. HTTP durum kodları gibi hep aynı uzunlukta olan değerlerde sorun görünmez. `LogAttributes.http.response.status_code:>=500` araması doğru sonucu (82) verdi, çünkü üç haneli sayıların metin sırası sayı sırasıyla aynıdır. Ama bu tesadüftür, kural değildir.

### Süreler nanosaniye cinsindendir

Traces kaynağında, ödeme sağlayıcısına yapılan ve 2 saniyeden uzun süren çağrıları arayalım:

```text
ServiceName:"odeme-api" SpanName:"POST odeme-saglayici" Duration:>2000
```

Sonuç: **1.215**, yani sağlayıcıya yapılan **bütün** çağrılar. Sebebi, `Duration` sütununun **nanosaniye** cinsinden olması. 2000 nanosaniye, 2 mikrosaniye eder. Her çağrı bundan uzun sürüyor. 2 saniye için dokuz sıfır gerekiyor:

```text
ServiceName:"odeme-api" SpanName:"POST odeme-saglayici" Duration:>2000000000
```

Sonuç: **53**. SQL modunda aynı koşulu daha okunaklı yazabilirsiniz: `Duration > 2e9`. Bu da 53 sonuç verdi.

| Süre | Nanosaniye |
|---|---|
| 1 milisaniye | `1000000` (1e6) |
| 100 milisaniye | `100000000` (1e8) |
| 1 saniye | `1000000000` (1e9) |

## 10.6 Türkçe karakterler ve büyük-küçük harf

Bu bölümün en önemli bulgusu bu. Aşağıdaki aramaların hepsini Logs kaynağında çalıştırdık:

| Arama | Sonuç | Beklenen |
|---|---|---|
| `Önbellekte` | 1.056 | 1.056 |
| `önbellekte` | **0** | 1.056 |
| `aşımı` | 15 | 15 |
| `AŞIMI` | **0** | 15 |
| `ALINDI` | **0** | "Ödeme alındı" log'ları |
| `ÖNBELLEKTE` | 1.056 | 1.056 |

Log gövdelerimizde "Önbellekte bulunamadı" ve "Ödeme alındı" gibi cümleler var. Tablo ilk bakışta tutarsız görünüyor: Tamamı büyük harfle yazılmış `ÖNBELLEKTE` bulundu, küçük harfle yazılmış `önbellekte` bulunamadı. `AŞIMI` da hiçbir şey bulamadı. Sebebi, ClickStack'in serbest metin aramasını çevirdiği SQL'de:

```sql
hasAllTokens(lower(Body), lower('önbellekte'))
```

ClickHouse'un `lower()` fonksiyonu yalnızca İngiliz alfabesindeki (ASCII) harfleri küçültür. Ö, Ç, Ş, Ğ, Ü ve İ harflerine dokunmaz. Bunu ClickHouse'ta doğrudan denedik:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT lower('ÖDEME ALINDI') AS lower_sonucu, lowerUTF8('ÖDEME ALINDI') AS lowerUTF8_sonucu"
```

```text
   ┌─lower_sonucu─┬─lowerUTF8_sonucu─┐
1. │ Ödeme alindi │ ödeme alindi     │
   └──────────────┴──────────────────┘
```

`lower()`, "ÖDEME"nin Ö'sünü olduğu gibi bıraktı. Tablodaki tutarsızlığın açıklaması bu. ClickStack hem log'un gövdesini hem de aramanızı `lower()`'dan geçirip karşılaştırıyor. Log'daki "Önbellekte", `lower()`'dan sonra yine "Önbellekte" olur, çünkü Ö değişmez. `ÖNBELLEKTE` araması da `lower()`'dan sonra "Önbellekte" olur ve eşleşir. `önbellekte` araması ise küçük ö ile kalır ve eşleşmez.

İkinci sorun Türkçeye özgü: **I ve ı harfleri**. Birçok dilde büyük I'nın küçüğü i'dir. Türkçede ise I'nın küçüğü ı, İ'nin küçüğü i'dir. Bilgisayarlar varsayılan olarak ilk kuralı uygular. `lower('ALINDI')` sonucu `alindi` oluyor, noktalı i ile. Log'da ise noktasız ı ile "alındı" yazıyor. Tablodaki `lowerUTF8` sütununda da durum aynı: Türkçe harfleri tanıyan `lowerUTF8` bile "ALINDI"yı "alindi" yaptı.

Alan aramalarında (`ServiceName:odeme` gibi "içerir" aramaları) ClickStack, `lower()` yerine ClickHouse'un `ILIKE` işlecini kullanıyor. `ILIKE` Ö ile ö'yü eşleştiriyor, ama I ile ı'yı eşleştirmiyor. Gövde için de alan araması yapabilirsiniz: `Body:önbellekte` araması 1.056 sonuç verdi, `Body:bellekte` de öyle. `ILIKE` kelime parçalarını da bulur. Yani alan aramaları daha hoşgörülü, ama Türkçe I/ı sorunu orada da var.

> **Dikkat:** Türkçe metin içeren log'larda serbest metin araması yaparken kelimeyi **log'da yazıldığı gibi**, büyük-küçük harfiyle birlikte yazın. Emin değilseniz `Body:` önekiyle bir **alan araması** yapın. `Body:önbellekte` araması 1.056 sonucun hepsini buldu, çünkü alan araması `ILIKE` kullanır ve Ö ile ö'yü eşleştirir. Bunun bir bedeli var: `ILIKE` metin indeksini kullanamaz, bu yüzden büyük veri setlerinde serbest metin aramasından yavaştır. I/ı sorunu da sürer. Uzun vadeli çözüm uygulamanın tarafındadır: Aranacak bilgileri (hata kodu, sipariş numarası, müşteri kimliği gibi) serbest metin içine gömmek yerine **attribute** olarak gönderin. `LogAttributes.hata.kodu:"ZAMAN_ASIMI"` gibi bir arama, dil kurallarından etkilenmez.

## 10.7 SQL modu

Lucene hızlı ve pratiktir, ama her soruyu soramazsınız. Dil seçiciden **SQL**'e geçtiğinizde arama kutusuna bir SQL `WHERE` koşulu yazabilirsiniz. ClickHouse'un bütün fonksiyonları kullanılabilir:

```sql
ServiceName = 'odeme-api' AND toFloat64OrZero(LogAttributes['odeme.tutar']) > 2000
```

![SQL modunda arama](gorseller/bolum-10/02-sql-modu.png)

SQL modu şu durumlarda Lucene'den iyidir:

- **Sayısal karşılaştırmalar**: 10.5'teki tuzağa düşmeden, `toFloat64OrZero` ile.
- **Hesaplamalar**: `Duration / 1e6 > 500` (500 milisaniyeden uzun).
- **Metin fonksiyonları**: `positionCaseInsensitiveUTF8(Body, 'önbellek') > 0`, `match(Body, 'S-[0-9]{4}')` gibi.
- **Map fonksiyonları**: `mapContains(LogAttributes, 'odeme.tutar')`.

SQL modunda attribute'lara Bölüm 5'teki gibi köşeli parantezle erişilir: `LogAttributes['odeme.yontemi']`. Metin karşılaştırmaları büyük-küçük harfe duyarlıdır.

## 10.8 Sütunlar, paylaşma ve kayıtlı aramalar

### Sütunlar

Sonuç tablosu varsayılan olarak zaman, servis, seviye ve gövdeyi gösterir. Tablonun üstündeki **Columns** alanı kaç sütun gösterildiğini söyler (`4 fields`) ve sütunları düzenlemenizi sağlar.

Gösterilen sütunlar, sayfanın adresinde (URL) `select` parametresi olarak durur. Bu, sütunları elle tanımlamanın da bir yolu. Aşağıdaki ekran görüntüsünde sütunları adresteki `select` parametresiyle şöyle tanımladık:

```text
Timestamp,ServiceName,SeverityText,LogAttributes['odeme.yontemi'] AS yontem,LogAttributes['odeme.tutar'] AS tutar,Body
```

`AS yontem` gibi bir takma ad vermezseniz, sütun başlığında `arrayElement(LogAttributes, 'odeme.yontemi')` gibi uzun bir ifade görünür.

![Ödeme yöntemi ve tutar sütunları eklenmiş sonuç tablosu](gorseller/bolum-10/03-sutunlar.png)

Hata veren ödemelerin çoğunun `kredi-karti` ile yapıldığını tabloya bakar bakmaz görüyoruz. Bu doğal: Ödemelerin yüzde 75'i zaten kredi kartıyla yapılıyor.

### Bir aramayı paylaşmak

Arama ekranının adresi, aramanın bütün durumunu taşır: kaynak, sorgu, dil, sütunlar ve zaman aralığı (`from` ve `to` parametreleri, milisaniye cinsinden). Adres çubuğundaki bağlantıyı bir ekip arkadaşınıza gönderdiğinizde, o da aynı sonuçları aynı zaman aralığında görür. Bir olay sırasında "şuna bak" demenin en hızlı yolu budur.

### Kayıtlı aramalar

Sık kullandığınız bir aramayı kaydetmek için sağ üstteki **Save** düğmesine tıklayın:

![Arama kaydetme penceresi](gorseller/bolum-10/04-aramayi-kaydet.png)

Pencere, aramanın SQL karşılığını özetler: Hangi sütunların, hangi tablodan, hangi koşulla ve hangi sırayla okunacağını. Aramaya bir ad ve isterseniz etiketler verin. Pencerenin altındaki uyarıya dikkat edin: **Custom time ranges aren't saved. Opens in live tail.** Kayıtlı arama, seçtiğiniz zaman aralığını saklamaz. Her açılışta canlı modda, en güncel verilerle açılır. Bu bilinçli bir tasarım. Kayıtlı arama bir "olay fotoğrafı" değil, tekrar tekrar sorulan bir sorudur.

Kaydedilen arama sol menüdeki **Saved searches** altında listelenir ve kendi adresine sahip olur:

![Kayıtlı arama](gorseller/bolum-10/05-kayitli-arama.png)

Kayıtlı aramanın sayfasında **Save** düğmesinin yerinde **Update** vardır. Aramada yaptığınız değişiklikleri bununla kaydedersiniz. Bölüm 13'te kayıtlı aramalara alarm bağlayacağız. "Son 5 dakikada 10'dan fazla ödeme hatası varsa haber ver" gibi bir alarm, tam olarak böyle bir kayıtlı aramanın üzerine kurulur.

## 10.9 Perde arkası: Lucene'den SQL'e

ClickStack, Lucene aramalarınızı ClickHouse'a göndermeden önce SQL'e çevirir. Bu çevirileri ClickHouse'un sorgu kayıtlarında (`system.query_log` tablosu) bulabilirsiniz. Bu bölümdeki aramalarımızın çevirilerinden bazıları:

| Lucene | SQL koşulu |
|---|---|
| `ServiceName:"odeme-api"` | `ServiceName = 'odeme-api'` |
| `ServiceName:odeme` | `ServiceName ILIKE '%odeme%'` |
| `-SeverityText:info` | `SeverityText NOT ILIKE '%info%'` |
| `zaman` | `hasAllTokens(lower(Body), lower('zaman'))` |
| `"zaman aşımı"` | `hasAllTokens(lower(Body), lower('zaman aşımı')) AND (lower(Body) LIKE lower('%zaman aşımı%'))` |
| `LogAttributes.odeme.yontemi:"havale"` | `has(LogAttributeItems, concat('odeme.yontemi', '=', 'havale'))` |
| `LogAttributes.odeme.yontemi:havale` | `LogAttributes['odeme.yontemi'] ILIKE '%havale%'` |
| `LogAttributes.url.path:*` | `notEmpty(LogAttributes['url.path']) = 1` |
| `LogAttributes.odeme.tutar:>2000` | `LogAttributes['odeme.tutar'] > '2000'` |
| `...status_code:[500 TO 599]` | `toFloat64OrNull(LogAttributes['http.response.status_code']) >= 500 AND ... <= 599` |

Bu tablo bölümdeki her davranışı açıklıyor:

- Tırnaksız arama `ILIKE '%...%'` olur, yani "içerir" ve büyük-küçük harfe duyarsızdır. Tırnaklı arama `=` olur, yani "tam eşittir" ve duyarlıdır.
- Serbest metin araması `lower()` kullanır. Türkçe harflerle ilgili sorunun kaynağı budur.
- `>` işleci metin karşılaştırmasına, aralık sözdizimi sayısal karşılaştırmaya çevrilir.

İki ilginç ayrıntı daha var. `hasAllTokens` fonksiyonu, `otel_logs` tablosundaki **metin indeksini** kullanır. Tablonun tanımında bu indeks şöyle görünüyor:

```sql
INDEX idx_lower_body lower(Body) TYPE text(tokenizer = 'splitByNonAlpha') GRANULARITY 100000000
```

İndeks, gövdenin `lower()`'dan geçirilmiş hâlindeki kelimeleri önceden ayıklayıp saklar. Serbest metin aramasının `lower()` kullanmasının asıl sebebi de bu: İndeksten yararlanabilmek için arama, indeksin tanımındaki ifadenin aynısını (`lower(Body)`) kullanmak zorunda. 10.6'daki Türkçe harf sorunu, bu performans tercihinin bir yan etkisi. ClickHouse böylece milyonlarca satırın gövdesini tek tek okumak yerine, aranan kelimenin geçtiği veri bloklarına doğrudan gider. Tırnaklı ifade aramasında `hasAllTokens` önce kelimeleri içeren blokları bulur, `LIKE` ise kelimelerin gerçekten yan yana geçip geçmediğini denetler.

Tam eşleşen attribute aramaları ise `LogAttributeItems` adlı bir sütunu kullanır. Bu bir **ALIAS** sütun: Diskte saklanmaz, her okunduğunda `LogAttributes` haritasındaki her çifti `anahtar=değer` biçiminde bir metne çevirerek hesaplanır. Ama üzerindeki metin indeksi diskte saklanır. Tırnaklı attribute aramalarının hızlı olmasının sebebi bu. Bölüm 16'da tablo yapısını ve indeksleri ayrıntılı inceleyeceğiz.

## Özet

- Alan adı yazmadan yapılan arama, Logs kaynağında **gövdede** (Body), Traces kaynağında **span adında** (SpanName) yapılır.
- `alan:değer` **içerir** demektir ve büyük-küçük harfe duyarsızdır. `alan:"değer"` **tam eşittir** demektir ve duyarlıdır. `Body:"..."` bu yüzden beklenmedik biçimde sıfır sonuç verebilir.
- Boşluk ve `AND` VE, `OR` VEYA, `-` ve `NOT` DEĞİL anlamına gelir. Parantezle gruplayabilirsiniz.
- Attribute'larda arama için önek gerekir: `LogAttributes.`, `SpanAttributes.`, `ResourceAttributes.`. `alan:*` o alanı olan kayıtları bulur.
- Attribute'larda `>`, `<` gibi işleçler değeri **metin olarak** karşılaştırır ve yanlış sonuç verebilir. Sayısal karşılaştırma için `[a TO b]` aralık sözdizimini ya da SQL modunu kullanın.
- `Duration` **nanosaniye** cinsindendir. 1 saniye `1000000000`'dur.
- Serbest metin araması **kelimenin tamamını** arar, ClickHouse'un `lower()` fonksiyonunu kullanır ve Türkçe harfleri küçültmez. `Body:kelime` biçimindeki alan araması Ö/ö farkını tolere eder ve kelime parçalarını bulur, ama daha yavaştır. I/ı farkı ikisinde de sorun çıkarır. Aranacak bilgileri attribute olarak gönderin.
- SQL modu ClickHouse'un bütün gücünü kullanmanızı sağlar.
- Arama ekranının adresi aramanın bütün durumunu taşır ve paylaşılabilir. Kayıtlı aramalar zaman aralığını saklamaz, her zaman canlı modda açılır.

## Kendinizi sınayın

1. `ServiceName:web` ile `ServiceName:"web"` aramaları arasındaki fark nedir? Hangisi `magaza-web` servisinin kayıtlarını da getirir?
2. `LogAttributes.odeme.tutar:>500` araması, 75 TL'lik bir ödemeyi neden sonuçlara dahil eder?
3. 300 milisaniyeden uzun süren span'leri Lucene ile nasıl ararsınız? SQL ile nasıl?
4. Bir log'un gövdesinde "Şifre doğrulanamadı" yazıyor. `şifre` araması neden bu log'u bulamaz? Bulan iki farklı arama yazın.
5. Kayıtlı bir aramayı açtığınızda, kaydettiğiniz andaki sonuçları neden görmezsiniz?
