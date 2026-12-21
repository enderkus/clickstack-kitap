# Bölüm 11 — Bir Arızanın İzini Sürmek: Servis Haritası, Event Deltas ve Olay Desenleri

Önceki bölümde aradığımız şeyi bildiğimizi varsaydık: "Ödeme servisinin hata log'larını getir." Gerçek bir arızada çoğu zaman elinizde yalnızca bir belirti olur: "Ödeme sayfası çok yavaş, bazı müşteriler ödeme yapamıyor." Hangi servisin, hangi sürümün, hangi koşulda sorun çıkardığını bilmezsiniz. Önce sorunun nerede olduğunu, sonra neden olduğunu bulmanız gerekir.

Bu bölümde Demo Mağaza'nın içine gizlediğimiz arızayı, ClickStack'in araştırma araçlarıyla adım adım bulacağız. Bir dedektif gibi çalışacağız: Önce olay yerine genel bir bakış, sonra şüphelileri daraltmak, sonra tek bir olayı ayrıntısıyla incelemek ve en sonunda hikâyeyi log'larla doğrulamak.

**Bu bölümde:**

- Servis haritasıyla sorunlu servisi bulmayı,
- Event Deltas ile yavaş isteklerin ortak özelliğini keşfetmeyi,
- Bir trace'in şelale görünümünü okumayı,
- Log'lardan trace'e, trace'ten log'lara geçmeyi,
- Olay desenleriyle binlerce log'u birkaç satıra indirmeyi,
- Bu araçların bir arıza araştırmasında nasıl birlikte kullanıldığını öğreneceksiniz.

**Örnek klasörü:** Bu bölüm yalnızca Demo Mağaza verisini kullanır (`ornekler/ortak/demo-magaza/`).

## 11.1 Olay

Demo Mağaza verisinin içinde gerçekçi bir arıza var. Bölüm 5'te onu SQL ile kabaca görmüştük. Şimdi onu hiç bilmiyormuş gibi yapalım. Elimizdeki tek bilgi, müşteri hizmetlerinden gelen şu not olsun:

> "Son yarım saatte ödeme sayfasıyla ilgili şikâyetler arttı. Sayfa çok uzun süre bekliyor, bazı müşteriler 'ödeme alınamadı' hatası görüyor."

Bölüm 10'daki gibi veriyi tazeleyin ve arayüzde zaman aralığını **Last 3 hours** yapın:

```bash
cd ornekler/ortak/demo-magaza
./yenile.sh
```

Arıza, verinin sonundan 25 ile 15 dakika önceki aralıkta yaşanıyor. Ekran görüntülerinde bu aralık 23:47 ile 23:57 arasına denk geliyor. Sizin ekranınızda saatler farklı olacak.

## 11.2 Genel bakış: Servis haritası

İlk soru: Sorun hangi serviste? Sol menüden **Service map**'e gidin. Bölüm 7'de Kitapçı uygulamasının haritasını görmüştük. Önceki bölümlerden kalan Kitapçı servisleri haritayı kalabalıklaştırmasın diye, haritanın üstündeki filtre kutusuna şunu yazın:

```text
ServiceName:"magaza-web" OR ServiceName:"katalog-api" OR ServiceName:"sepet-api" OR ServiceName:"odeme-api"
```

![Demo Mağaza'nın servis haritası, hata oranına göre renklendirilmiş](gorseller/bolum-11/04-servis-haritasi.png)

Harita, trace'lerdeki istemci ve sunucu span'lerinden çıkarılır. Hangi servisin hangisini çağırdığını kimse elle çizmedi. Sağ üstteki kutuda üç görünüm var:

- **Error rate**: Düğümün rengi, servisin hata oranını gösterir. Gri hatasız, koyu kırmızı yüzde 5 ve üzeri demek.
- **Latency**: Renk, servisin gecikmesini gösterir.
- **Throughput**: Düğümün büyüklüğü her görünümde istek hacmini gösterir (**Node size = throughput**).

Tablo net: `odeme-api` koyu kırmızı. `magaza-web` açık kırmızı, çünkü ödeme hataları ona da yansıyor. Ama `magaza-web`'in bütün istekleri arasında ödeme hataları küçük bir pay tutuyor. Katalog ve sepet servisleri temiz.

Haritanın üstündeki **Sampling 10%** ayarı, haritanın span'lerin yüzde 10'luk bir örneğinden çizildiğini söyler. Büyük veri setlerinde haritanın hızlı açılması için böyle yapılır. Kaydırıcıyla oranı artırabilirsiniz.

İlk şüpheli belli: ödeme servisi. Ama "ödeme servisi bozuk" demek yetmez. Her ödeme mi yavaş, yoksa yalnızca bazıları mı? Bazılarıysa, onları diğerlerinden ayıran ne?

## 11.3 Şüphelileri daraltmak: Event Deltas

Arama ekranına geçin, kaynak olarak **Traces**'i seçin ve ödeme servisinin karşıladığı istekleri arayın:

```text
ServiceName:"odeme-api" SpanName:"POST /odeme"
```

Sol paneldeki **Analysis Mode** bölümünden **Event Deltas**'ı seçin:

![Event Deltas: ödeme isteklerinin sürelerinin zamana göre ısı haritası](gorseller/bolum-11/01-event-deltas.png)

Üstteki grafik bir **ısı haritası**. Yatay eksen zaman, dikey eksen istek süresi (logaritmik ölçekte). Her nokta, o zamanda o süreye sahip isteklerin yoğunluğunu gösterir. Grafiğin büyük kısmında istekler 100 ile 500 milisaniye arasında yoğunlaşmış. Ama 23:47 ile 23:57 arasında, bir saniyenin üzerinde, 5 saniyeye kadar uzanan bir küme var. Belirti bu: O on dakikada bazı ödemeler çok yavaş.

Grafiğin altında, bu isteklerdeki attribute'ların dağılımları var. Asıl güç burada. Fareyle ısı haritasında yavaş kümenin etrafına bir dikdörtgen çizin:

![Event Deltas: seçilen yavaş istekler (kırmızı) ile diğerlerinin (yeşil) karşılaştırması](gorseller/bolum-11/02-event-deltas-karsilastirma.png)

ClickStack şimdi iki grubu karşılaştırıyor: Seçtiğiniz istekler (**Selection**, kırmızı) ve geri kalanlar (**Background**, yeşil). Her attribute için iki grubun dağılımı yan yana çiziliyor. Farkın en belirgin olduğu attribute'lar üst sıralara geliyor:

- **`service.version`**: Seçilen yavaş isteklerin neredeyse tamamı `1.9.0` sürümünden. Geri kalanların neredeyse tamamı `1.8.1`.
- **`http.response.status_code`** ve **`StatusCode`**: Yavaş isteklerin yaklaşık üçte biri hatayla (`502`, `Error`) bitmiş. Diğerlerinde hata neredeyse yok.
- **`odeme.yontemi`**: İki grupta dağılım hemen hemen aynı. Ödeme yöntemi sorunun sebebi değil.

Yani suçlu bir ödeme yöntemi ya da bir müşteri grubu değil, **bir sürüm**. O on dakika boyunca ödeme servisinin 1.9.0 sürümü çalışmış ve bu sürüm yavaş.

Bu çıkarımı SQL ile de doğrulayalım:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT ResourceAttributes['service.version'] AS surum, count() AS istek,
         round(quantile(0.5)(Duration) / 1e6) AS p50_ms, round(quantile(0.95)(Duration) / 1e6) AS p95_ms,
         countIf(StatusCode = 'Error') AS hata, round(hata / istek * 100, 1) AS hata_yuzde
  FROM otel_traces WHERE ServiceName = 'odeme-api' AND SpanName = 'POST /odeme'
  GROUP BY surum ORDER BY surum"
```

```text
   ┌─surum─┬─istek─┬─p50_ms─┬─p95_ms─┬─hata─┬─hata_yuzde─┐
1. │ 1.8.1 │  1006 │    226 │    441 │   21 │        2.1 │
2. │ 1.9.0 │   209 │   1365 │   5004 │   61 │       29.2 │
   └───────┴───────┴────────┴────────┴──────┴────────────┘
```

1.9.0 sürümünde ortanca süre altı kat, hata oranı on dört kat daha yüksek. Ödeme yöntemine göre dağılımın iki sürümde de neredeyse aynı olduğunu da gördük: 1.9.0'da ödemelerin yüzde 72'si, 1.8.1'de yüzde 75'i kredi kartıyla.

Event Deltas'ın değeri şurada: Biz ona hiçbir şüpheli söylemedik. "Sürüme bak" demedik. Yalnızca "şu yavaş isteklerle diğerleri arasındaki fark ne?" diye sorduk. Yüzlerce attribute'u kendisi taradı ve farkı en üste koydu. Bu, Bölüm 1'de konuştuğumuz "bilinmeyen bilinmeyenler" sorusunun cevabıdır: Neyi arayacağınızı bilmediğinizde bile veriye soru sorabilmek.

> **İpucu:** Event Deltas'ın karşılaştırmayı anlamlı yapabilmesi için span'lerinizde zengin attribute'lar olmalı. Sürüm, ortam, bölge, müşteri tipi, özellik bayrağı (feature flag) gibi bilgileri span'lere ya da resource'a eklemek, bir gün sorunun cevabını tek bir sürüklemeyle bulmanızı sağlar. Bölüm 6'da kendi attribute'larımızı eklemeyi bunun için öğrendik.

## 11.4 Tek bir olayı incelemek: Trace şelalesi

Artık sorunun hangi sürümde olduğunu biliyoruz. Ama 1.9.0 sürümü **neden** yavaş? Bunun için tek bir yavaş isteğin içine bakmamız gerekiyor. En uç örnekleri, yani 5 saniye süren ödeme sağlayıcısı çağrılarını arayalım:

```text
SpanName:"POST odeme-saglayici" Duration:>=5000000000
```

Bölüm 10'dan hatırlayın: `Duration` nanosaniye cinsinden, 5 saniye dokuz sıfırla yazılıyor. 15 sonuç geliyor. Birine tıklayın:

![Zaman aşımına uğrayan bir ödeme isteğinin trace'i](gorseller/bolum-11/03-zaman-asimi-trace.png)

Bu, bir isteğin baştan sona hikâyesi. Panelin üst kısmı şunu özetliyor: **4 spans, 2 logs, 6 errors · Total duration: 5.01s**. Şelaleyi yukarıdan aşağı okuyalım:

1. `magaza-web` `POST /odeme`: Kullanıcının isteği. 5,009 saniye sürmüş.
2. `magaza-web` `POST odeme-api`: Web servisinin ödeme servisine yaptığı çağrı (istemci span'i).
3. `odeme-api` `POST /odeme`: Ödeme servisinin bu çağrıyı karşılaması (sunucu span'i).
4. `odeme-api` `POST odeme-saglayici`: Ödeme servisinin dış ödeme sağlayıcısına yaptığı çağrı. Tam **5 saniye** sürmüş ve hatayla bitmiş.

Çubukların uzunluklarına bakın: Üstteki üç span'in neredeyse bütün süresi, en alttaki sağlayıcı çağrısı tarafından dolduruluyor. Ödeme servisinin kendi işi birkaç milisaniye. Zaman, dış sağlayıcıyı beklerken geçiyor.

Sağdaki panelde seçili span'in ayrıntıları var: **504 Gateway Timeout** cevabı ve `StatusMessage` alanındaki `zaman aşımı` açıklaması. Ödeme servisi sağlayıcıyı 5 saniye beklemiş, cevap gelmeyince vazgeçmiş.

Şelalenin altındaki iki satır span değil, **log**. Simgelerindeki liste işaretinden ayırt edebilirsiniz. Bu log'lar trace kimliği taşıdıkları için ClickStack onları trace'in içinde, üretildikleri ana göre yerleştirdi: Ödeme servisinin "Ödeme sağlayıcısı zaman aşımı" log'u ve web servisinin `POST /odeme 502` erişim log'u. "6 errors" sayısı da buradan geliyor: 4 hatalı span ve 2 hata log'u. Bölüm 4'te log'lara trace kimliği eklemenin neden önemli olduğunu söylemiştik. İşte karşılığı: Bir isteğin bütün log'larını aramak zorunda kalmadan, trace'in içinde görüyoruz.

Panelin üstündeki sekmeler başka açılardan bakmayı sağlar:

- **Trace Logs**: Bu trace'e ait bütün log'lar, liste hâlinde.
- **Service Map**: Yalnızca bu trace'in geçtiği servislerin haritası.
- **Surrounding Context**: Bu span'den hemen önce ve sonra gelen kayıtlar.

Ters yön de var: Bir log'un ayrıntı panelinde, log bir trace'e bağlıysa sağ üstte **View Trace** düğmesi çıkar. Bölüm 10'daki "Ödeme hataları" aramasından bir log açıp bu düğmeye tıklarsanız, doğrudan bu ekrana gelirsiniz.

## 11.5 Hikâyeyi doğrulamak: Olay desenleri

Trace bize tek bir isteğin hikâyesini anlattı. Peki bütün hatalar zaman aşımı mı? Log'lara toplu bakalım. Kaynak olarak **Logs**'u seçin ve arayın:

```text
ServiceName:"katalog-api" OR ServiceName:"odeme-api"
```

2.271 log var. Hepsini tek tek okumak yerine **Analysis Mode** bölümünden **Event Patterns**'ı seçin:

![Olay desenleri: 2.271 log dört desene indirildi](gorseller/bolum-11/05-olay-desenleri.png)

ClickStack log gövdelerini karşılaştırdı, değişen kısımları (ürün numarası, tutar gibi) `<*>` ile değiştirdi ve benzer log'ları gruplayıp saydı. 2.271 log dört satıra indi:

| Desen (anlamı) | Sayı | Seviye |
|---|---|---|
| Ödeme alındı: `<*>` TL | ~1.133 | info |
| Önbellekte bulunamadı: urun:`<*>` | ~1.056 | warn |
| Ödeme sağlayıcısı hatalı cevap döndü (502) | ~67 | error |
| Ödeme sağlayıcısı zaman aşımı (5000 ms) | ~15 | error |

Sorumuzun cevabı son iki satırda: 82 ödeme hatasının yalnızca 15'i zaman aşımı. 67'si ise sağlayıcının **hatalı cevap** (502) döndürmesi. Yani 1.9.0 sürümünde iki ayrı belirti var: Sağlayıcı çağrıları yavaşlamış ve bir kısmı hatalı cevapla dönmüş. Her satırın solundaki küçük grafik, desenin zamana göre dağılımını gösterir. İki hata deseninin grafiğinde, arıza penceresinde yoğunlaşma görülüyor.

Sayıların başındaki `~` işareti, bunların tahmini olduğunu belirtir. Bizim verimizde gerçek sayılarla birebir aynı çıktılar: 1.215 ödeme log'undan 82'si hata, 1.133'ü başarılı.

**Pattern Expression** kutusu, desenlerin hangi sütundan çıkarılacağını belirler. Varsayılan değer log gövdesidir (Body). Buraya başka bir sütun ya da ifade yazabilirsiniz.

### Türkçe karakterlerde bir görüntüleme hatası

Ekran görüntüsüne yakından bakarsanız desen metinlerinin bozuk göründüğünü fark edeceksiniz. Arayüzde "Ödeme alındı: `<*>` TL" yerine şu yazıyor:

```text
ÖÖdeme alındıı<*>ı: <*>.TL TL
```

Bazı harfler iki kez yazılmış, kelimelerin arasına fazladan ı harfleri girmiş. Tablodaki desen metinlerini biz düzelterek yazdık. Bu hatanın Türkçe karakterlerden kaynaklandığını doğrulamak için aynı ekranı, yalnızca İngiliz alfabesi karakterleri içeren `magaza-web` erişim log'larıyla açtık:

![Olay desenleri: ASCII karakterli log'larda desenler temiz görünüyor](gorseller/bolum-11/06-olay-desenleri-ascii.png)

Desenler tertemiz: `GET /urunler 200 <*>`, `GET /urunler/<*> 200 <*>`, `POST /odeme 502 <*>`. Bozulma yalnızca Ö, ı, ğ gibi çok baytlı (UTF-8) karakterler içeren log'larda ortaya çıkıyor.

> **Dikkat:** ClickStack 2.49.0'da olay desenleri, Türkçe karakter içeren log'larda desen metnini bozuk gösteriyor. Gruplama ve sayılar doğru, yalnızca metnin görüntüsü bozuk. Desenleri okurken bunu aklınızda tutun. Desenin gerçek metnini görmek için, desenin bozulmamış bir kelimesiyle (örneğin `TL` ya da `urun`) Results Table görünümünde arama yapıp log'ların kendisine bakabilirsiniz. Bölüm 10'daki arama sorunlarıyla birlikte düşündüğünüzde, log mesajlarında aranacak ve gruplanacak bilgileri attribute olarak göndermenin önemi bir kez daha ortaya çıkıyor.

## 11.6 Araştırmanın özeti

Beş dakikalık bir araştırmayla şuraya vardık:

| Adım | Araç | Soru | Cevap |
|---|---|---|---|
| 1 | Servis haritası | Sorun hangi serviste? | `odeme-api` |
| 2 | Event Deltas | Yavaş istekleri diğerlerinden ayıran ne? | Sürüm: `1.9.0` |
| 3 | Trace şelalesi | Yavaş bir istekte zaman nereye gidiyor? | Dış ödeme sağlayıcısına yapılan çağrıya |
| 4 | Olay desenleri | Hataların türleri neler? | 67 hatalı cevap (502), 15 zaman aşımı |

Müşteri hizmetlerine verilecek cevap da, ekibe yazılacak olay raporu da bu tablodan çıkar. Ekran görüntülerimizdeki saatlerle: "23:47'de devreye alınan ödeme servisi 1.9.0 sürümü, ödeme sağlayıcısıyla iletişimde yavaşlığa ve hatalara yol açtı. 23:57'de 1.8.1'e geri dönülünce sorun ortadan kalktı. Bu sürede 209 ödeme denemesinin 61'i başarısız oldu."

Demo Mağaza'nın verisinde geri dönüş zaten yapılmış: 15 dakika önceden beri istekler yine 1.8.1 sürümüne gidiyor. Gerçek bir olayda bu tabloyu, geri dönüşe karar vermek için kullanırdınız. Bölüm 12'de bu soruları sürekli izleyen bir dashboard kuracak, Bölüm 13'te de böyle bir arızayı müşteriler fark etmeden önce bize haber verecek alarmlar tanımlayacağız.

## Özet

- **Servis haritası**, trace'lerden otomatik olarak çıkarılır. Hata oranı, gecikme ve hacme göre renklendirilir ve sorunlu servisi bir bakışta gösterir. Hızlı açılması için span'lerin bir örneğiyle (varsayılan yüzde 10) çizilir.
- **Event Deltas**, span sürelerini bir ısı haritasında gösterir. Bir bölge seçtiğinizde, seçilen span'lerle diğerlerinin attribute dağılımlarını karşılaştırır ve en büyük farkları en üste koyar. Neyi arayacağınızı bilmediğinizde en güçlü araçtır.
- **Trace şelalesi**, bir isteğin hangi servislerden geçtiğini ve zamanın nereye harcandığını gösterir. Trace kimliği taşıyan log'lar şelalenin içinde görünür. Log'dan trace'e **View Trace** düğmesiyle geçilir.
- **Olay desenleri**, benzer log'ları gruplayıp sayar ve binlerce log'u birkaç satıra indirir.
- ClickStack 2.49.0'da olay desenleri Türkçe karakter içeren log'larda desen metnini bozuk gösterir. Sayılar doğrudur.
- Bir araştırma genelden özele gider: önce hangi servis, sonra hangi koşul, sonra tek bir örnek, en sonunda toplu doğrulama.

## Kendinizi sınayın

1. Servis haritasında bir servis gri görünüyor ama kullanıcılar o servisin yavaş olduğunu söylüyor. Haritada neyi değiştirirsiniz?
2. Event Deltas'ta yavaş istekleri seçtiğinizde `odeme.yontemi` dağılımı iki grupta neredeyse aynı çıktı. Bu size ne söyler?
3. Bir trace'te üst span 5 saniye, altındaki dış çağrı span'i 4,9 saniye sürüyor. Optimizasyona nereden başlarsınız?
4. Bir log'un trace şelalesinin içinde görünmesi için log'da hangi alanların dolu olması gerekir?
5. Olay desenleri 10.000 log'u tek bir desene indirdi. Bu iyi bir haber mi, kötü bir haber mi? Hangi duruma göre değişir?
