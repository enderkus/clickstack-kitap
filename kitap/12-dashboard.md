# Bölüm 12 — Dashboard'lar: Veriyi Bir Bakışta Görmek

Bölüm 11'de bir arızayı adım adım araştırdık. Araştırma, bir şeylerin ters gittiğini bildiğinizde yaptığınız iştir. Ama çoğu zaman sorulan soru "ne bozuldu?" değil, "her şey yolunda mı?" sorusudur. Bu soruyu her sabah, her sürümden sonra, her kampanya gününde sorarsınız ve cevabını saniyeler içinde görmek istersiniz. Dashboard bunun için var.

İyi bir dashboard bir arabanın gösterge paneline benzer. Sürücü motorun içini görmez, ama hızı, yakıtı ve motor sıcaklığını bir bakışta görür. Bir ibre kırmızıya döndüğünde de kaputu açması gerektiğini anlar. Bu bölümde Demo Mağaza ve Kitapçı için böyle iki panel kuracağız.

**Bu bölümde:**

- Chart Explorer ile grafik oluşturmayı,
- Toplama fonksiyonlarını, yüzdelikleri ve formülleri,
- Dashboard kurmayı, filtre eklemeyi ve sayı biçimlendirmeyi,
- Dashboard'ları JSON dosyası olarak saklamayı ve içe aktarmayı,
- Metrik grafiklerinde sayaç metriklerinin bir tuzağını,
- SQL tabanlı kutular yazmayı,
- Hazır dashboard'ları ve şablonları öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-12-dashboard/`

## 12.1 Hazırlık

Bu bölümde üç veri kaynağı kullanacağız:

1. **Demo Mağaza**: Bölüm 10 ve 11'deki deterministik trace ve log verisi.
2. **Kitapçı**: Bölüm 9'daki uygulama yığını (web, katalog, PostgreSQL, Redis, Nginx).
3. **Sunucu metrikleri**: Bölüm 8'deki ajanın `host_metrics` alıcısı.

Bölüm 9'daki yığın çalışmıyorsa başlatın, Bölüm 8'deki ajanı da yeniden çalıştırın:

```bash
export CLICKSTACK_API_KEY=...   # Bölüm 3'te kopyaladığınız anahtar

cd ornekler/bolum-09-entegrasyonlar && docker compose up -d && cd -
cd ornekler/bolum-08-collector && docker compose up -d && cd -
```

Demo Mağaza verisini tazeleyin:

```bash
cd ornekler/ortak/demo-magaza
./yenile.sh
```

Son olarak Kitapçı'da bilinen sayıda satış yapalım. Bölüm 6'da katalog servisine `kitapci.satis` adında bir sayaç metriği eklemiştik. Bu sayacı birazdan dashboard'da göreceğiz. Sonucu doğrulayabilmek için kaç satış yaptığımızı bilmemiz gerekiyor:

```bash
cd ornekler/bolum-12-dashboard
./satis-yap.sh
```

```text
kitap 1 -> HTTP 200
kitap 1 -> HTTP 200
...
kitap 4 -> HTTP 200
Toplam 12 satış yapıldı.
```

Betik beşer saniye arayla 12 satış yapar: 5 İnce Memed, 4 Kürk Mantolu Madonna, 3 Saatleri Ayarlama Enstitüsü. Yaklaşık bir dakika sürer. Bu sayıları aklınızda tutun.

## 12.2 Chart Explorer ile ilk grafik

Her dashboard kutusu (tile) bir grafiktir. Grafikler de **Chart Explorer**'da oluşturulur. Sol menüden **Chart explorer**'a gidin. Zaman aralığını **Last 3 hours** yapın ve şu ayarları girin:

1. **Data Source**: `Traces`
2. Toplama: **Count of Events** (varsayılan)
3. **Where**: `SpanKind:"Server"`
4. **Group By**: `ServiceName`

Ardından **Run**'a tıklayın:

![Chart Explorer: servislere göre istek sayısı](gorseller/bolum-12/01-ilk-grafik.png)

Her servis için bir çizgi var. Her nokta, o dakikada servisin karşıladığı istek sayısı. Where kutusundaki `SpanKind:"Server"` koşulu önemli: Bir istek, servisler arasında dolaşırken hem istemci (Client) hem sunucu (Server) span'leri üretir. Yalnızca sunucu span'lerini saymak, her servisin **karşıladığı** istekleri verir. Bu koşulu kaldırırsanız sayılar ikiye katlanır.

Grafikte Demo Mağaza'nın dört servisinin yanında `web` ve `katalog` da görünüyor. Bunlar Kitapçı uygulamasının servisleri, önceki bölümlerde ürettiğimiz trafiğin izleri.

Grafiğin altındaki **Generated SQL** bölümünü açın. ClickStack'in bu grafik için ClickHouse'a gönderdiği sorgu orada:

```sql
SELECT
  countIf((SpanKind = 'Server')),
  ServiceName,
  toStartOfInterval(toDateTime(Timestamp), INTERVAL 1 minute) AS `__hdx_time_bucket`
FROM
  `default`.`otel_traces`
WHERE
  (
    Timestamp >= fromUnixTimestamp64Milli(1797808140000)
    AND Timestamp < fromUnixTimestamp64Milli(1797812040000)
  )
  AND ((SpanKind = 'Server'))
GROUP BY
  ServiceName,
  toStartOfInterval(toDateTime(Timestamp), INTERVAL 1 minute) AS `__hdx_time_bucket`
...
```

Her grafik, arka planda bir `GROUP BY` sorgusudur. **Group By** kutusuna yazdığınız ifade `GROUP BY`'a, zaman ekseni de `toStartOfInterval` ile dakikalık dilimlere dönüşür. Bölüm 5'te yazdığımız SQL sorgularıyla aynı yapı. Bir grafiğin neden beklediğiniz sonucu vermediğini anlamak istediğinizde ilk bakacağınız yer burasıdır.

> **Not:** Where kutusu, aslında her serinin kendi koşuludur. Sorguda bu yüzden hem `countIf(SpanKind = 'Server')` hem de `WHERE` içinde aynı koşul var. Tek seri olduğunda ClickStack koşulu `WHERE`'e de ekleyerek okunacak veriyi azaltır. Birden fazla seri eklediğinizde her serinin koşulu ayrı ayrı uygulanır. Bunu 12.4'te kullanacağız.

## 12.3 Toplama fonksiyonları ve yüzdelikler

"Count of Events" yazan açılır listede şu seçenekler var:

| Seçenek | Ne hesaplar? |
|---|---|
| Count of Events | Olay (satır) sayısı |
| Sum | Bir sütunun toplamı |
| 99th / 95th / 90th Percentile | Yüzdelikler (p99, p95, p90) |
| Median | Ortanca (p50) |
| Average | Ortalama |
| Maximum / Minimum | En büyük / en küçük değer |
| Count Distinct | Farklı değerlerin sayısı |
| Any | Gruptaki herhangi bir değer |
| Custom | Kendi SQL toplama ifadeniz |

Count dışındaki seçenekler bir sütun ister. Listeden **95th Percentile**'ı seçin. Yanında bir sütun kutusu belirecek. Oraya `Duration / 1e6` yazın. Bölüm 10'dan hatırlayın: `Duration` nanosaniye cinsinden, `1e6`'ya (bir milyon) bölmek milisaniye verir. Where ve Group By aynı kalsın:

![Servislere göre p95 süre (milisaniye)](gorseller/bolum-12/02-p95.png)

Bölüm 11'deki arızanın izi burada da görünüyor: `odeme-api`'nin p95 süresi 23:47 ile 23:57 arasında 5 saniyeye fırlıyor, `magaza-web`'inki de onunla birlikte yükseliyor.

**Neden ortalama değil de yüzdelik?** Ortalama, yavaş istekleri hızlı isteklerin arasında eritir. 100 istekten 95'i 100 milisaniye, 5'i 5 saniye sürse ortalama 345 milisaniye çıkar. Bu sayı ne hızlı isteklerin ne yavaş isteklerin deneyimini anlatır. p95 ise "isteklerin yüzde 95'i bu süreden kısa" der. Yukarıdaki örnekte p95, 5 saniyeye çok yakın çıkar ve sorunu açıkça gösterir. Kullanıcı deneyimini izlerken p95 ve p99, ortalamadan çok daha dürüst göstergelerdir.

> **Not:** ClickStack yüzdelikleri ClickHouse'un yaklaşık `quantile` fonksiyonuyla hesaplıyor. Bu fonksiyon büyük veride örnekleme yaparak hızlı çalışır. Demo Mağaza'nın web servisi için dashboard'umuz p95'i 254 ms gösterdi. Aynı değeri SQL'de tam hesaplayan `quantileExact` ile hesapladığımızda 261,3 ms çıktı. Küçük farklar normaldir. Eğilimi görmek için yaklaşık değer yeterlidir.

## 12.4 Formüller: Hata yüzdesi

"Kaç hata oldu?" sorusu tek başına yanıltıcıdır. Saatte 100 hata, saatte 1.000 istek alan bir serviste felakettir, saatte 1.000.000 istek alan bir serviste önemsiz olabilir. Asıl soru "isteklerin yüzde kaçı hatalı?" sorusudur. Bunun için iki seriyi birbirine bölmemiz gerekir.

Chart Explorer'ı sıfırdan açın, kaynak olarak `Traces`'i seçin ve **Add Series** ile ikinci bir seri ekleyin. Serileri şöyle doldurun:

- **A**: Count of Events, Where: `ServiceName:"magaza-web" SpanKind:"Server" StatusCode:"Error"`
- **B**: Count of Events, Where: `ServiceName:"magaza-web" SpanKind:"Server"`

Sonra **Add Formula**'ya tıklayın ve formül kutusuna `A / B * 100` yazın. Seriler A, B, C diye harflerle adlandırılır. Formül bu harflerle yapılan bir aritmetik işlemdir. **Show input series** anahtarını kapatırsanız grafikte yalnızca formülün sonucu görünür:

![Formül: web servisinin hata yüzdesi](gorseller/bolum-12/03-formul.png)

Normal zamanlarda hata yüzdesi sıfır ile yüzde 1,5 arasında gidip geliyor. Arıza penceresinde yüzde 4'ü aşıyor. Bu grafik, Bölüm 13'te kuracağımız alarmların doğal adayı.

## 12.5 Görselleştirme türleri

Şimdiye kadar hep zaman serisi (Time Series) çizdik. Chart Explorer'ın üstündeki sekmeler başka görselleştirmeler sunar:

| Tür | Ne zaman kullanılır? |
|---|---|
| **Time Series** | Bir değerin zaman içindeki değişimi. Çizgi, yığılmış çubuk ya da alan olarak çizilebilir |
| **Table** | Gruplara göre birden fazla değeri yan yana görmek (uç nokta başına istek sayısı ve p95 gibi) |
| **Number** | Tek bir sayı: toplam istek, hata yüzdesi, toplam ciro |
| **Bar** / **Pie** | Kategorilerin karşılaştırması |
| **Search** | Bir aramanın sonuç listesi (son hatalar gibi) |
| **Heatmap** | Sürelerin dağılımı. Bölüm 11'deki Event Deltas ısı haritasının dashboard'daki karşılığı |
| **Patterns** | Bölüm 11'deki olay desenleri |
| **Markdown** | Açıklama metni, bağlantılar, notlar |

Sağ üstteki **Builder / SQL** anahtarı ise grafiği kutucuklarla değil, doğrudan SQL ile tanımlamanızı sağlar. Ona 12.9'da geleceğiz.

## 12.6 İlk dashboard

Sol menüden **Dashboards**'a, oradan **New Dashboard**'a gidin. Boş, geçici bir dashboard açılır. Üstteki uyarı bunu söyler: *This is currently an unsaved, temporary dashboard.* **Save dashboard** ile kaydedene kadar bu dashboard kalıcı değildir.

**Add** düğmesine, ardından **New Tile**'a tıklayın:

![Yeni kutu düzenleyicisi: Chart Explorer'ın aynısı](gorseller/bolum-12/04-yeni-tile.png)

Açılan pencere Chart Explorer'ın aynısıdır. Tek farkı, en üstte bir ad (**Chart Name**) ve açıklama (**Description**) alanının olması. Önceki bölümlerdeki grafiklerden birini burada kurup **Save** derseniz dashboard'a ilk kutunuzu eklemiş olursunuz. Kutuları dashboard üzerinde taşıyabilir ve boyutlandırabilirsiniz.

Kutuları tek tek elle eklemek öğreticidir ama yavaştır. Demo Mağaza için on kutuluk hazır bir dashboard'u örnek klasörüne koyduk. Bölüm 9'daki gibi içe aktaralım: **Dashboards** sayfasında **Import**'a tıklayın, `ornekler/bolum-12-dashboard/panolar/demo-magaza.json` dosyasını seçin. Eşleme ekranında kaynakların (`Traces`, `Logs`) doğru eşlendiğini görüp **Finish Import**'a tıklayın. Zaman aralığını **Last 3 hours** yapın:

![Demo Mağaza dashboard'u: üst kısım](gorseller/bolum-12/05-demo-pano.png)

Üst sırada dört **Number** kutusu var:

| Kutu | Değer | Nasıl hesaplanıyor? |
|---|---|---|
| Toplam istek | 12,000 | Web servisinin sunucu span'lerinin sayısı |
| Hata yüzdesi | 0.68 % | 12.4'teki formül: 82 / 12.000 × 100 |
| p95 süre (ms) | 254 ms | `Duration / 1e6`'nın 95. yüzdeliği |
| Tahsil edilen ödeme (TL) | ₺1,431,778.73 | Başarılı ödeme log'larındaki `odeme.tutar` attribute'unun toplamı |

Son kutu, toplama işleminin yalnızca trace'lerde değil log'larda da yapılabildiğini gösteriyor. `odeme.tutar` bir metin attribute'u olduğu için sütun ifadesi olarak `toFloat64OrZero(LogAttributes['odeme.tutar'])` kullandık. Bölüm 10'daki "metin karşılaştırması" dersinin bir uygulaması bu: Sayısal işlem yapmadan önce değeri sayıya çevirmek gerekiyor.

Sayıların görünümü, kutunun **Display Settings** ayarlarından gelir. Binlik ayırıcı, ondalık basamak sayısı, birim (`%`, `ms`) ve para birimi simgesi (`₺`) buradan ayarlanır. Ekran görüntülerinde sayılar İngilizce biçimde görünüyor: Binlik ayırıcı virgül, ondalık ayırıcı nokta.

Aşağı kaydırın:

![Demo Mağaza dashboard'u: alt kısım](gorseller/bolum-12/06-demo-pano-alt.png)

- **Ödeme servisi: sürüme göre istek**: Yığılmış çubuklar. 1.9.0 sürümünün (sarı) on dakikalık penceresi, Bölüm 11'de bulduğumuz hikâyeyi tek bir grafikte anlatıyor.
- **En yavaş uç noktalar**: Bir **Table** kutusu. Servis ve uç nokta adına göre gruplanmış, p95 süreye göre büyükten küçüğe sıralanmış. En üstte 1.808,6 ms ile web servisinin `POST /odeme` uç noktası var.
- **Son hatalar**: Bir **Search** kutusu. `SeverityText:"error"` aramasının sonuçları, en yenisi üstte.
- **Notlar**: Bir **Markdown** kutusu. Dashboard'u açan birine ne gördüğünü anlatmak için.

### Dashboard'un varsayılan sorgusu ve filtreler

Dashboard'un üstündeki arama kutusunda `ResourceAttributes.deployment.environment.name:"uretim"` yazıyor. Bu, dashboard'un **varsayılan sorgusu**. Bütün kutulara, kendi koşullarına ek olarak uygulanır. Demo Mağaza'nın servisleri `uretim` ortamında, Kitapçı'nınki `gelistirme` ortamında çalışıyor. Bu tek satır, Kitapçı'nın verisini bütün kutulardan dışarıda tutuyor. Bölüm 5'te demo verisini ayırmak için kullandığımız `deployment.environment.name` attribute'u, burada da aynı işi görüyor.

Arama kutusunun altında **Servis** adında bir filtre var. Bu bir **dashboard filtresi**. Açılır listeden `odeme-api`'yi seçin:

![Servis filtresi: odeme-api seçildi](gorseller/bolum-12/07-servis-filtresi.png)

Alttaki grafikler artık yalnızca ödeme servisini gösteriyor. Ama üstteki kutulara dikkat: Toplam istek **0**, hata yüzdesi ve p95 **N/A**. Bu bir hata değil, filtrelerin nasıl çalıştığının sonucu. Filtre, her kutunun kendi koşuluna **VE** ile eklenir. Toplam istek kutusunun koşulu `ServiceName:"magaza-web"`. Filtre buna `ServiceName IN ('odeme-api')` ekleyince iki koşulu birden sağlayan bir span kalmıyor.

Ders şu: Bir dashboard'a filtre koyacaksanız, kutuların koşullarını filtreyle çelişmeyecek biçimde yazın. Filtrelenmesi gereken kutularda servis adını koşula gömmeyin, belirli bir servise sabitlenmesi gereken kutuları da ayrı bir dashboard'a koyun.

> **İpucu:** Filtre ve zaman aralığı adres çubuğundaki URL'ye yazılır. Bir dashboard'un "odeme-api, dün akşam 23:00-00:00" görünümünü bir ekip arkadaşınıza göstermek için URL'yi kopyalamanız yeterli.

## 12.7 Dashboard'u kod olarak saklamak

Dashboard'un sağ üstündeki **⋮** menüsünde **Export Dashboard** seçeneği var. Tıkladığınızda dashboard bir JSON dosyası olarak iner. Dosya adı dashboard'un adıdır: `Demo Mağaza — Servis Sağlığı.json`. İçe aktardığımız dosya ile dışa aktarılan dosya aynı yapıda:

```json
{
  "version": "0.1.0",
  "name": "Demo Mağaza — Servis Sağlığı",
  "tiles": [
    {
      "id": "hata", "x": 6, "y": 0, "w": 6, "h": 5,
      "config": {
        "name": "Hata yüzdesi",
        "source": "Traces",
        "displayType": "number",
        "numberFormat": { "output": "number", "mantissa": 2, "unit": "%" },
        "select": [
          { "aggFn": "count", "aggCondition": "StatusCode:\"Error\"", "aggConditionLanguage": "lucene", "valueExpression": "", "alias": "Hatalı" },
          { "aggFn": "count", "aggCondition": "", "aggConditionLanguage": "lucene", "valueExpression": "", "alias": "Toplam" }
        ],
        "formulas": [{ "expression": "A / B * 100", "alias": "Hata yüzdesi" }],
        "where": "ServiceName:\"magaza-web\" SpanKind:\"Server\"",
        "whereLanguage": "lucene"
      }
    }
  ],
  "filters": [
    { "id": "servis", "name": "Servis", "type": "QUERY_EXPRESSION", "expression": "ServiceName", "source": "Traces" }
  ],
  "savedQuery": "ResourceAttributes.deployment.environment.name:\"uretim\"",
  "savedQueryLanguage": "lucene"
}
```

Alanları arayüzdeki karşılıklarıyla eşleştirelim:

- **`x`, `y`, `w`, `h`**: Kutunun konumu ve boyutu. Dashboard 24 sütunluk bir ızgaradır. `w: 6` çeyrek genişlik, `w: 12` yarım genişlik demektir.
- **`source`**: Kaynağın **adı**. İçe aktarırken bu ad, hedef ClickStack'teki bir kaynakla eşlenir. Dosyayı başka bir ClickStack'e taşıdığınızda kaynaklarınızın adı farklıysa eşleme ekranında düzeltirsiniz.
- **`displayType`**: `line`, `stacked_bar`, `table`, `number`, `pie`, `bar`, `search`, `heatmap`, `markdown` gibi.
- **`select`**: Seriler. `aggFn` toplama fonksiyonu (`count`, `sum`, `avg`, `quantile`...), `valueExpression` sütun ifadesi, `aggCondition` serinin kendi Where koşulu. Yüzdelikler `"aggFn": "quantile", "level": 0.95` biçiminde yazılır.
- **`where`**: Kutunun bütün serilerine uygulanan koşul.
- **`filters`** ve **`savedQuery`**: Dashboard filtresi ve varsayılan sorgu.

Dashboard'ları JSON olarak saklamanın üç faydası var. Birincisi, dosyayı Git'e koyduğunuzda her değişiklik kayıt altına alınır ve kimin neyi değiştirdiği görünür. İkincisi, aynı dashboard'u test ve üretim ortamlarındaki ClickStack'lere aynen kurabilirsiniz. Üçüncüsü, bir dashboard yanlışlıkla silindiğinde dakikalar içinde geri gelir. Bölüm 18'de dashboard'ları REST API ile otomatik olarak kurmayı da göreceğiz.

> **Dikkat:** İçe aktarma ekranı hatalı bir dosyada yalnızca *Failed to Import Dashboard* ve *Invalid input* der, hangi alanın hatalı olduğunu söylemez. Biz bunu, bir Markdown kutusuna `source` alanı koymayı unuttuğumuzda yaşadık: Markdown kutusu bir veri kaynağı kullanmasa da `source` alanı zorunlu. Elle JSON yazıyorsanız, değişiklikleri küçük adımlarla yapın ve her adımda içe aktarmayı deneyin. En güvenli yol, kutuyu arayüzde kurup dışa aktarmak ve JSON'u oradan almaktır.

## 12.8 Metrik grafikleri ve sayaç tuzağı

Şimdiye kadar trace ve log'ları grafiğe döktük. Sıra metriklerde. Örnek klasöründeki ikinci dashboard'u, `panolar/kitapci-altyapi.json` dosyasını içe aktarın. Zaman aralığını, `satis-yap.sh`'i çalıştırmadan biraz öncesinden şu ana kadar olacak şekilde seçin. Örneğin satışları 10 dakika önce yaptıysanız **Last 15 minutes** yeterli:

![Kitapçı dashboard'u: satışlar ve PostgreSQL bağlantıları](gorseller/bolum-12/08-kitapci-pano.png)

Üst sıradaki üç kutu aynı soruyu soruyor: "Bu aralıkta kaç kitap satıldı?" Cevabını bildiğimiz bir soru: 12. Kutuların cevapları:

| Kutu | Yöntem | Sonuç |
|---|---|---|
| Satış (log sayısı) | `"Satış yapıldı"` log'larının sayısı | **12** |
| Satış (kitapci.satis, Sum) | `kitapci.satis` metriğinin **Sum**'ı | **8** |
| Satılan kitaplar (SQL) | Aynı metrikten SQL ile | **5 + 4 + 3 = 12** |

Aynı metrik, iki farklı hesapla iki farklı sonuç veriyor. Grafik oluşturucu dört satışı kaybetmiş. Nedenini anlamak için Bölüm 4'e dönmemiz gerekiyor.

### Neden 8?

`kitapci.satis` bir **kümülatif sayaç**. Her worker, açıldığından beri kaç satış yaptığını tutar ve bu toplamı 10 saniyede bir gönderir: 1, 1, 2, 3, 3, 4... Bir aralıktaki satış sayısını bulmak için ardışık değerlerin farkını almak gerekir. ClickStack bunu sizin yerinize yapar. Generated SQL'de şu ifadeyi görürsünüz:

```sql
greatest(
  Value - lagInFrame(toNullable(Value), 1, NULL) OVER (
    PARTITION BY AttributesHash ORDER BY TimeUnix
  ),
  0
) AS Rate
```

`lagInFrame` her değerden bir önceki değeri çıkarır. Ama seçili aralıktaki **ilk** değerin bir öncesi yoktur, `NULL` döner ve o nokta hesaba katılmaz. Uzun süredir çalışan bir sayaçta bu küçük bir kayıptır: Yalnızca aralığın başındaki ilk 10 saniyenin artışı kaybolur.

Bizim durumumuz farklı. "İnce Memed" ve "Kürk Mantolu Madonna" bu worker'larda ilk kez satıldı. Her kitap adı ve her worker için ayrı bir zaman serisi (Bölüm 4'teki deyimle ayrı bir **seri**) doğdu ve her serinin ilk değeri 1'di. Dört yeni serinin ilk değerleri kayboldu: 12 − 4 = 8. Aynı şey, servis yeniden başladığında da olur: Yeni süreç yeni bir `service.instance.id` ile yeni seriler başlatır ve her serinin ilk değeri kaybolur.

Bunu SQL ile de doğruladık. ClickStack'in hesabını aynen tekrarlayan sorgu da 8 verdi. Daha geniş bir aralıkta, log'lara göre 32 satış yapılmışken grafik oluşturucu 10 gösterdi.

### Ne yapmalı?

- **Kesin sayılar için olayları sayın.** "Kaç satış oldu?", "kaç hata oldu?" gibi soruların cevabını log ya da span sayarak verin. Her satış bir log satırı ürettiği için sayı kesindir.
- **Sayaç metriklerini eğilim için kullanın.** "Satışlar artıyor mu, azalıyor mu?", "dakikada kaç istek geliyor?" gibi sorularda ilk noktanın kaybı önemsizdir. Ortadaki **Satışlar (kitapci.satis)** grafiği de bunu gösteriyor: Satışların ne zaman yoğunlaştığı doğru, toplamı eksik.
- **Kesin toplam metrikten gerekiyorsa SQL yazın.** Üçüncü kutu bunu yapıyor. Onu bir sonraki bölümde inceleyeceğiz.

> **Not:** Bölüm 9'da PostgreSQL'in bağlantı sayısı ve veritabanı boyutu metriklerinde de benzer bir durumla karşılaşmıştık. Onlar `sum` türünde ama monoton değiller, yani azalabilirler. ClickStack bütün `sum` metriklerini aynı fark hesabıyla çiziyor. Anlık değeri göstermesi gereken bu metrikler için de SQL tabanlı bir kutu gerekiyor.

## 12.9 SQL tabanlı kutular

Grafik oluşturucu çoğu soruya yeter. Yetmediğinde, kutunun düzenleyicisinde sağ üstteki **SQL** anahtarına geçip sorguyu kendiniz yazarsınız. Kitapçı dashboard'undaki **Satılan kitaplar (SQL)** kutusunun üzerine gelip sağ üstteki **⋮** menüsünden **Edit**'i seçin:

![SQL tabanlı kutunun düzenleyicisi](gorseller/bolum-12/10-sql-tile.png)

Bir SQL kutusunun üç parçası var. **Connection**, sorgunun gönderileceği ClickHouse bağlantısıdır (`Local ClickHouse`). **Source** isteğe bağlıdır, birazdan anlatacağımız uyarılarla ilgilidir. Altta da sorgunun kendisi yer alır:

```sql
SELECT
  kitap,
  sum(son - onceki) AS satis
FROM (
  SELECT
    Attributes['kitap.ad'] AS kitap,
    ResourceAttributes['service.instance.id'] AS ornek,
    argMaxIf(Value, TimeUnix, TimeUnix <= $__toTime) AS son,
    argMaxIf(Value, TimeUnix, TimeUnix < $__fromTime) AS onceki
  FROM otel_metrics_sum
  WHERE MetricName = 'kitapci.satis' AND TimeUnix <= $__toTime
  GROUP BY kitap, ornek
)
GROUP BY kitap
HAVING satis > 0
ORDER BY satis DESC
```

İç sorgu her seri (kitap ve worker ikilisi) için iki değer buluyor. `son`, aralığın sonundaki sayaç değeri. `onceki` ise aralık başlamadan önceki son değer. Seri aralığın içinde doğduysa öncesinde hiç değer yoktur ve `argMaxIf` 0 döner. Aradaki fark, o serinin aralıktaki satış sayısıdır. Dış sorgu da worker'ları toplayıp kitap başına sonucu veriyor. Bölüm 6'da "iki worker'ın son değerlerinin toplamı" dediğimiz hesabın, zaman aralığına uyarlanmış hâli bu.

`$__fromTime` ve `$__toTime` birer **makro**. ClickStack sorguyu göndermeden önce bunları dashboard'un seçili zaman aralığıyla değiştirir. Kullanabileceğiniz başlıca makrolar şunlar:

| Makro | Anlamı |
|---|---|
| `$__fromTime`, `$__toTime` | Seçili aralığın başı ve sonu (DateTime) |
| `$__timeFilter(sütun)` | `sütun` aralığın içinde mi? (WHERE için hazır koşul) |
| `$__timeInterval(sütun)` | `sütun`'u grafiğin zaman dilimlerine böler (zaman serileri için) |
| `$__filters` | Dashboard filtreleri (kutuda bir Source seçiliyse) |
| `$__sourceTable` | Seçili Source'un tablosu |

Bölüm 9'da PostgreSQL bağlantı sayısını doğru çizeceğimizi söylemiştik. Dashboard'daki **PostgreSQL bağlantı sayısı (SQL)** kutusu bunu yapıyor:

```sql
SELECT
  $__timeInterval(TimeUnix) AS zaman,
  max(Value) AS baglanti
FROM otel_metrics_sum
WHERE MetricName = 'postgresql.backends'
  AND $__timeFilter(TimeUnix)
GROUP BY zaman
ORDER BY zaman
```

Bir zaman serisi kutusu olduğu için ClickStack sonuçtaki ilk tarih sütununu (`zaman`) yatay eksene, sayısal sütunları (`baglanti`) çizgilere dönüştürür. Metin sütunu olsaydı, her değeri için ayrı bir çizgi çizerdi. Grafikte bağlantı sayısı 1 görünüyor. Bu, ajanın ölçüm yapmak için açtığı kendi bağlantısı. Katalog servisi her istekte bağlantıyı açıp kapattığı için 10 saniyelik ölçüm anlarına nadiren denk geliyor.

Düzenleyicinin altındaki iki uyarıya dikkat edin: *SQL should include the $__sourceTable macro...* ve *SQL should include the $__filters macro...*. Bunlar hata değil, öneridir. Kutu sorunsuz çalışıyor. ClickStack şunu hatırlatıyor: Sorguda `$__filters` kullanmazsanız dashboard filtreleri bu kutuya uygulanmaz. Bizim kutularımız filtre kullanmadığı için uyarıları görmezden gelebiliriz. Filtreli bir dashboard'da, kutuya bir Source seçip `WHERE` içine `AND $__filters` eklemek gerekir.

> **Dikkat:** SQL kutuları salt okunur modda çalışır, yalnızca `SELECT` sorgularına izin verilir. Bir kutuda tek bir sorgu olabilir. ClickStack belgelerindeki bir örnekte süre `avg(Duration) / 1000 AS avg_duration_ms` diye hesaplanıyor. `Duration` nanosaniye cinsinden olduğu için 1.000'e bölmek **mikrosaniye** verir, milisaniye için 1.000.000'a (`1e6`) bölmek gerekir. Belgelerden örnek alırken birimleri kontrol edin.

## 12.10 Sunucu metrikleri

Kitapçı dashboard'unun alt sırasında, Bölüm 8'deki ajanın topladığı sunucu metrikleri var:

![Kitapçı dashboard'u: CPU ve bellek kullanımı](gorseller/bolum-12/09-kitapci-pano-alt.png)

Bu iki metrik `gauge` türünde, yani her ölçüm anlık bir değerdir ve fark hesabı gerekmez. 12.8'deki tuzak burada yok. Kutuların ayarları şöyle:

- **CPU kullanımı**: `system.cpu.utilization` metriğinin ortalaması (Average). Where: `Attributes.state:"user" OR Attributes.state:"system"`. Group By: `Attributes['state']`. İşlemci zamanı `user`, `system`, `idle` (boşta) gibi durumlara bölünür. Boşta geçen zamanı dışarıda bırakıp işlemcinin ne kadar çalıştığına bakıyoruz.
- **Bellek kullanımı**: `system.memory.utilization` metriğinin ortalaması, Where: `Attributes.state:"used"`.

İki metrik de 0 ile 1 arasında bir oran olarak gelir. Kutunun sayı biçimini **percent** yaptığımızda ClickStack değeri 100 ile çarpıp yüzde olarak gösteriyor: 0,1 değeri %10 olarak görünüyor.

Metrik kaynağında bir seri tanımlarken sütun ifadesi yazmazsınız. Onun yerine metriğin adını ve türünü seçersiniz. JSON'da bu, `"metricName": "system.cpu.utilization", "metricType": "gauge"` alanlarıyla ifade edilir. Bu metriklerde değeri `Value * 100` gibi bir ifadeyle dönüştürmeyi denedik. Grafik oluşturucu ifadeyi dikkate almadı, ham değeri çizdi. Birim dönüşümü için sayı biçimlendirmeyi kullanın.

## 12.11 Hazır dashboard'lar ve şablonlar

Her şeyi sıfırdan kurmanız gerekmiyor. **Dashboards** sayfasının üstünde dört hazır dashboard var:

![Dashboard listesi: hazır dashboard'lar ve içe aktardıklarımız](gorseller/bolum-12/11-dashboard-listesi.png)

- **Services**: HTTP servislerinin hata oranı, istek hacmi, gecikmesi ve en çok zaman harcanan uç noktalar. Trace verisinden otomatik olarak çıkarılır.
- **ClickHouse**: ClickStack'in kendi veritabanının sağlığı ve sorgu performansı.
- **Kubernetes**: Küme, düğüm ve pod metrikleri.
- **LLM**: Büyük dil modeli çağrıları, token kullanımı ve maliyet.

**Services** dashboard'unu Demo Mağaza'nın zaman aralığıyla açtığınızda, bizim kurduğumuz dashboard'un benzerini hiçbir şey yapmadan görürsünüz:

![Hazır Services dashboard'u](gorseller/bolum-12/13-services.png)

Hata oranı grafiğinde arıza penceresi, en çok zaman harcayan uç noktalar listesinde de yüzde 71,12 ile `POST /odeme` en üstte. Üstteki **HTTP Service**, **Database** ve **Errors** sekmeleri farklı açılardan bakmayı sağlar.

Listenin altındaki **Browse dashboard templates** bağlantısı şablonlar sayfasını açar:

![Dashboard şablonları](gorseller/bolum-12/12-sablonlar.png)

Şablonlar, OpenTelemetry'nin çalışma zamanı (runtime) metrikleri için hazırlanmış dashboard'lardır: .NET, Go, JVM, Node.js ve Python. **Import**'a tıkladığınızda şablon, 12.6'daki içe aktarma ekranıyla dashboard'larınıza eklenir. **Browser RUM** şablonu ise tarayıcıdan gelen verileri (sayfa yükleme süreleri, Core Web Vitals) gösterir. Tarayıcı verisiyle Bölüm 14'te tanışacağız.

## İyi bir dashboard için birkaç ilke

Bu bölümü teknik olmayan birkaç öneriyle bitirelim:

- **Bir dashboard, bir soru.** "Ödeme akışı sağlıklı mı?" sorusunun dashboard'u ile "veritabanı sunucusu iyi mi?" sorusununki ayrı olmalı. Her şeyi gösteren bir dashboard hiçbir şeyi göstermez.
- **En önemli sayılar sol üstte.** Göz bir sayfayı sol üstten okumaya başlar. Hata yüzdesi ve p95 gibi "her şey yolunda mı?" sayılarını oraya koyun, ayrıntıları aşağıya.
- **Oranlar mutlak sayılardan iyidir.** "82 hata" yerine "yüzde 0,68 hata".
- **Ortalama yerine yüzdelik.** p95 ve p99, kullanıcıların gerçek deneyimini anlatır.
- **Bağlam ekleyin.** Bir Markdown kutusu, gece yarısı dashboard'u ilk kez açan nöbetçi mühendise neye bakması gerektiğini söyleyebilir.

## Temizlik

Bölüm 13'te Kitapçı yığınını ve Demo Mağaza verisini kullanmaya devam edeceğiz. Bölüm 8'in ajanını kapatabilirsiniz:

```bash
cd ornekler/bolum-08-collector && docker compose down
```

## Özet

- Her grafik arka planda bir `GROUP BY` sorgusudur. **Generated SQL** bölümü, ClickStack'in gönderdiği sorguyu gösterir.
- Count dışındaki toplama fonksiyonları bir sütun ifadesi ister. Süreler nanosaniyedir, milisaniye için `Duration / 1e6` yazılır. Yüzdelikler yaklaşık hesaplanır.
- **Formüller**, serileri harfleriyle (A, B...) birleştirir. `A / B * 100` ile hata yüzdesi hesaplanır.
- Dashboard'un **varsayılan sorgusu** ve **filtreleri** bütün kutulara VE ile eklenir. Kutuların koşulları filtrelerle çelişmemelidir.
- Dashboard'lar **Export Dashboard** ile JSON olarak dışa aktarılır, **Import** ile içe aktarılır. JSON'u Git'te saklamak değişiklikleri izlenebilir kılar.
- ClickStack, kümülatif sayaçları ardışık farklarla çizer ve aralıktaki her serinin ilk noktasını kaybeder. 12 satışlık testimizde grafik oluşturucu 8 gösterdi. Kesin sayılar için olayları sayın ya da SQL yazın.
- **SQL tabanlı kutular**, `$__fromTime`, `$__timeFilter`, `$__timeInterval` gibi makrolarla dashboard'un zaman aralığına bağlanır. Dashboard filtrelerinin uygulanması için `$__filters` gerekir.
- **Services**, **ClickHouse**, **Kubernetes** ve **LLM** hazır dashboard'ları ile çalışma zamanı metrik şablonları, sıfırdan başlamadan değer üretir.

## Kendinizi sınayın

1. Bir trace kaynağında Where koşulu olmadan Count of Events çizdiğinizde sayılar beklediğinizin neden yaklaşık iki katı çıkar?
2. Bir servisin ortalama yanıt süresi 120 ms, p99'u 4 saniye. Kullanıcılar hakkında ne söyleyebilirsiniz?
3. Dashboard'a "Servis" filtresi eklediniz ama bir kutu filtreden etkilenmiyor. Kutu bir SQL kutusu. Neyi kontrol edersiniz?
4. Saatte bir yeniden başlatılan bir serviste `http.server.requests` sayacını Sum ile toplayan bir Number kutusu, gerçek istek sayısından neden daha düşük değer gösterir?
5. Ekibinizin dashboard'larını üç farklı ortamda (test, ön üretim, üretim) aynı tutmak istiyorsunuz. Nasıl bir yol izlersiniz?
