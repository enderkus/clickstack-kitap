# Bölüm 1 — Gözlemlenebilirlik: Sistemlerimizi Neden ve Nasıl İzleriz?

Bir araç kullanmayı öğrenmeden önce, o aracın hangi sorunu çözdüğünü anlamak gerekir. Bu bölümde ClickStack'e henüz dokunmayacağız. Onun yerine gözlemlenebilirliğin ne olduğunu, hangi verilere dayandığını ve bu veriler için neden ClickHouse gibi bir veritabanının seçildiğini konuşacağız.

**Bu bölümde:**

- İzleme ile gözlemlenebilirlik arasındaki farkı,
- Dört temel telemetri sinyalini (log, metrik, trace ve oturum kaydı),
- Bu sinyallerin neden birbirine bağlanması gerektiğini,
- Geniş olay ve kardinalite kavramlarını,
- Gözlemlenebilirlik verisi için neden sütun tabanlı bir veritabanı seçildiğini öğreneceksiniz.

Bu bölümde komut çalıştırmayacağız. Buradaki kavramlar, sonraki bölümlerde ekrana bakarken neyi neden gördüğünüzü anlamanızı kolaylaştıracak.

## 1.1 Bir cuma akşamı

Küçük bir e-ticaret sitesinin yazılım ekibinde çalıştığınızı düşünün. Cuma akşamı müşteri hizmetlerinden bir mesaj gelir: "Bazı müşteriler ödeme sayfasının çok yavaş olduğunu söylüyor. Birkaçı siparişini tamamlayamamış."

Aklınıza hemen birkaç soru gelir. Bütün müşteriler mi etkileniyor, yoksa bir kısmı mı? Sorun ne zaman başladı? Ödeme servisinde mi, veritabanında mı, yoksa dışarıdaki ödeme sağlayıcısında mı? Bugün öğleden sonra çıkan yeni sürümle bir ilgisi var mı?

Elinizdekilere bakarsınız. Sunucuların işlemci grafiği normal görünüyor. Log dosyaları üç ayrı sunucuya dağılmış, her birine bağlanıp tek tek arama yapmanız gerekiyor. Ödeme servisi başka bir ekibin sorumluluğunda ve onların log'larına erişiminiz yok. Bir saat sonra hâlâ tahmin yürütüyorsunuz.

Gözlemlenebilirlik, o bir saati birkaç dakikaya indirmekle ilgilidir.

## 1.2 İzleme ve gözlemlenebilirlik

**İzleme (monitoring)**, önceden belirlediğiniz soruların cevabını sürekli takip etmektir: "İşlemci kullanımı %90'ı geçti mi?", "Disk doluyor mu?", "Site ayakta mı?" Bu soruları önceden bilirsiniz ve eşiklerini önceden koyarsınız. İzleme, bilinen sorunları yakalamakta iyidir.

**Gözlemlenebilirlik (observability)** ise bir sistemin dışarıya verdiği çıktılara bakarak içinde ne olduğunu anlayabilme yeteneğidir. Terim kontrol teorisinden gelir. Rudolf E. Kálmán 1960'ta, iç durumu çıktılarından çıkarılabilen bir sistemi "gözlemlenebilir" olarak tanımlamıştı. Yazılım dünyasında bunun pratik karşılığı şu soruyla özetlenebilir: Daha önce hiç düşünmediğiniz bir soruyu, yeni kod yazıp canlıya çıkarmadan sorabiliyor musunuz?

Örneğin: "Yalnızca mobil uygulamadan gelen, sepet tutarı 500 TL'nin üzerinde olan ve kampanya kodu kullanan müşterilerin ödemeleri mi yavaş?" Böyle bir soru için önceden hazırlanmış bir grafik yoktur. Sistem gözlemlenebilirse, bu sorunun cevabı birkaç filtreyle bulunur.

Kısaca: İzleme bir şeylerin **ters gittiğini** söyler. Gözlemlenebilirlik ise **neden** ters gittiğini bulmanıza yardım eder.

İkisi birbirinin rakibi değildir. İyi bir gözlemlenebilirlik platformu izleme işini de yapar, eşik koyar ve alarm üretir. Asıl fark, alarm çaldıktan sonra elinizde ne kadar ayrıntı olduğundadır.

## 1.3 Telemetri: Sistemin dışarıya verdiği sinyaller

Bir sistemin kendi durumu hakkında dışarıya gönderdiği veriye **telemetri** denir. Gözlemlenebilirlikte dört temel telemetri türü vardır ve ClickStack dördünü de toplar.

### Log'lar

Log, belirli bir anda olan bir olayın kaydıdır. Bir geminin seyir defterine benzer: Her satırda bir zaman ve o anda ne olduğu yazar.

```text
2026-12-20 22:09:31 INFO  Sipariş oluşturuldu: S-5001
2026-12-20 22:09:32 ERROR Ödeme sağlayıcısı zaman aşımı (5000 ms)
```

Log'lar en tanıdık sinyaldir. Her programcı bir noktada `print` ya da `console.log` yazmıştır. Güçlü yanları ayrıntıdır. Bir hatanın tam mesajını, hangi kullanıcıda ve hangi parametrelerle oluştuğunu söyleyebilirler. Zayıf yanları hacimleridir. Yoğun bir sistem saatte milyonlarca satır üretebilir ve bunların içinden doğru satırı bulmak iyi bir arama altyapısı gerektirir.

Log'lar iki biçimde yazılabilir. **Yapısız (unstructured)** log düz bir metin satırıdır. **Yapılandırılmış (structured)** log ise alanlara ayrılmış bir kayıttır:

```json
{"zaman": "2026-12-20T22:09:31Z", "seviye": "INFO", "mesaj": "Sipariş oluşturuldu", "siparis_id": "S-5001", "tutar": 249.90}
```

Yapılandırılmış log'larda "tutarı 200 TL'den fazla olan siparişler" gibi sorular doğrudan sorulabilir. Yapısız log'larda ise bu bilgiyi önce metnin içinden ayıklamanız gerekir. Bu kitap boyunca yapılandırılmış log'ları tercih edeceğiz.

### Metrikler

Metrik, zaman içinde ölçülen sayısal bir değerdir. Bir arabanın gösterge paneline benzer: Hız, devir ve yakıt seviyesi size her anın ayrıntısını değil, genel durumu gösterir.

```text
http.server.requests  (dakikadaki istek)  12:00 → 240    12:01 → 251    12:02 → 1830
system.memory.usage   (bellek, bayt)      12:00 → 3,1 G  12:01 → 3,1 G  12:02 → 3,2 G
```

Metrikler ucuzdur. Bir sayıyı on saniyede bir kaydetmek, her isteği ayrı ayrı kaydetmekten çok daha az yer kaplar. Bu yüzden uzun süre saklanabilir ve alarmlar için idealdir. Zayıf yanları ayrıntıyı kaybetmeleridir. Bir metrik "Saat 12:02'de istekler arttı" der, ama bu isteklerin kimden geldiğini genellikle söyleyemez.

Üç temel metrik türüyle karşılaşacaksınız. Bölüm 4'te her birini kendi elimizle göndereceğiz:

- **Gauge (gösterge):** O anki değerdir, artabilir de azalabilir de. Örnek: bellek kullanımı ya da kuyrukta bekleyen iş sayısı.
- **Sum (toplam) ya da counter (sayaç):** Hep artan bir toplamdır. Örnek: uygulama başladığından beri gelen toplam istek sayısı.
- **Histogram:** Değerlerin dağılımıdır. Örnek: İsteklerin yüzde kaçı 100 ms'nin altında, yüzde kaçı 1 saniyenin üstünde tamamlandı?

### Trace'ler

Modern bir uygulamada tek bir kullanıcı isteği birçok parçadan geçer. "Siparişi tamamla" düğmesine basıldığında istek önce web sunucusuna, oradan sipariş servisine, sipariş servisinden stok veritabanına ve ödeme servisine, ödeme servisinden de dışarıdaki ödeme sağlayıcısına gider.

**Trace**, bu yolculuğun tamamının kaydıdır. Kargo takip sayfası gibi düşünebilirsiniz: Paketin hangi aktarma merkezinden ne zaman geçtiğini ve her merkezde ne kadar beklediğini gösterir.

Trace'in her bir adımına **span** denir. Her span'in bir adı, başlangıç zamanı ve süresi vardır. Ayrıca hangi span'in içinde çalıştığını gösteren bir **ebeveyn (parent)** bilgisi taşır. Bölüm 4'te göndereceğimiz örnek trace şöyle görünecek:

```text
POST /siparisler            ████████████████████████████████  180 ms
  └─ SELECT stok                ██████████████████████        120 ms
```

Bu görünüme **şelale (waterfall)** denir. Tek bakışta isteğin 180 ms sürdüğünü ve bunun 120 ms'sinin veritabanı sorgusunda geçtiğini görürsünüz. Cuma akşamı senaryosundaki "Sorun nerede?" sorusunun en hızlı cevabı genellikle trace'lerdedir.

Bir trace'e ait bütün span'ler aynı **trace kimliğini (trace ID)** taşır. Farklı servislerden gelen parçalar bu kimlik sayesinde birleştirilir. Bu yönteme **dağıtık izleme (distributed tracing)** denir.

### Oturum kayıtları (session replay)

Dördüncü sinyal kullanıcı tarafından gelir. Oturum kaydı, bir kullanıcının tarayıcıda gördüğü sayfayı, tıklamalarını ve sayfalar arasındaki gezinmesini yeniden oynatılabilir biçimde saklar. "Müşteri ödeme sayfasında takıldı" şikâyeti geldiğinde, o müşterinin ekranında ne olduğunu izleyebilirsiniz.

Oturum kaydı bir video değildir. Sayfanın yapısı (DOM) ve bu yapıdaki değişiklikler kaydedilir, oynatma sırasında sayfa yeniden çizilir. Bu konuyu Bölüm 14'te ayrıntılı olarak işleyeceğiz.

### Dört sinyal yan yana

| Sinyal | Cevapladığı soru | Güçlü yanı | Zayıf yanı |
|---|---|---|---|
| Log | Tam olarak ne oldu? | Ayrıntı ve bağlam | Hacim; doğru satırı bulmak zor |
| Metrik | Genel durum nasıl, ne değişti? | Ucuz, uzun saklanır, alarm için ideal | Ayrıntıyı kaybeder |
| Trace | İstek nereden geçti, nerede zaman harcadı? | Servisler arası akışı gösterir | Uygulamaya enstrümantasyon gerektirir |
| Oturum kaydı | Kullanıcı ne gördü, ne yaptı? | Kullanıcı deneyimini doğrudan gösterir | Yalnızca ön yüzü kapsar |

## 1.4 Sinyalleri birbirine bağlamak

Uzun yıllar bu sinyaller ayrı araçlarda tutuldu: log'lar bir araçta, metrikler bir başkasında, trace'ler üçüncü bir araçta. Bu yaklaşıma "gözlemlenebilirliğin üç sütunu" da denir. Pratikteki sorunu şudur: Bir sorunu araştırırken araçlar arasında gidip gelirsiniz. Metrik grafiğinde bir sıçrama görürsünüz, o saatin log'larını başka bir araçta zaman aralığıyla ararsınız, ilgili trace'i bulmak için de üçüncü araca geçersiniz.

Çözüm sinyalleri **ilişkilendirmektir (correlation)**. Bir log kaydı, yazıldığı anda hangi trace'in hangi span'i içinde olduğunu bilirse, log'dan trace'e tek tıkla geçilebilir. Bölüm 4'te tam olarak bunu yapacağız: Gönderdiğimiz log'a trace kimliğini ekleyecek ve ClickStack arayüzünde log'un ayrıntısından trace şelalesine tek tıkla geçeceğiz.

ClickStack'in temel fikri de budur: Dört sinyal aynı veritabanında, aynı arayüzde ve ortak kimliklerle birbirine bağlı olarak durur.

## 1.5 Geniş olaylar ve kardinalite

Sonraki bölümlerde sık sık karşınıza çıkacak iki kavram daha var.

### Geniş olaylar (wide events)

Klasik bir log satırı kısadır: bir zaman, bir seviye ve bir mesaj. **Geniş olay** ise tek bir iş birimi (örneğin bir HTTP isteği) hakkında bilinen her şeyi tek kayıtta toplar: hangi kullanıcı, hangi uygulama sürümü, hangi ülke, sepet tutarı, ödeme yöntemi, veritabanında geçen süre, sonucun önbellekten gelip gelmediği...

```json
{
  "zaman": "2026-12-20T22:09:31Z", "servis": "siparis-servisi", "surum": "1.4.2",
  "http.route": "/siparisler", "http.status": 201, "sure_ms": 180,
  "musteri.id": "M-1001", "musteri.ulke": "TR", "sepet.tutar": 249.90,
  "odeme.yontemi": "kredi-karti", "kampanya.kodu": "YILBASI25", "db.sure_ms": 120
}
```

Bu tür kayıtlar, önceden tahmin etmediğiniz soruları sormanızı sağlar. Cuma akşamı senaryosundaki "Yalnızca kampanya kodu kullananların ödemeleri mi yavaş?" sorusu, bu kayıtlar üzerinde bir filtre ve bir gruplamadan ibarettir.

OpenTelemetry'de bu ek bilgiler, span'lere ve log'lara **attribute (öznitelik)** olarak eklenir. Bölüm 4'te bir span'e `musteri.id` attribute'u ekleyeceğiz.

### Kardinalite

Kardinalite, bir alanın kaç farklı değer alabildiğidir. `http.method` alanının kardinalitesi düşüktür (GET, POST, PUT, DELETE gibi bir avuç değer). `musteri.id` ya da `istek.id` gibi alanlarınki ise yüksektir, milyonlarca farklı değer alabilirler.

Bu ayrım önemlidir. Pek çok geleneksel metrik sistemi, her farklı etiket kombinasyonu için ayrı bir zaman serisi tutar. Bir metriğe `musteri.id` etiketi eklemek milyonlarca ayrı seri anlamına gelir ve bu sistemler böyle bir yük altında zorlanır. Oysa "Hangi müşteri etkilendi?" sorusu tam da yüksek kardinaliteli bir alana dayanır.

Gözlemlenebilirlik için seçilen veritabanının bu tür alanlarda da hızlı arama ve gruplama yapabilmesi gerekir. Bu bizi ClickHouse'a getiriyor.

## 1.6 Neden ClickHouse?

ClickHouse, büyük veri kümeleri üzerinde hızlı analitik sorgular çalıştırmak için tasarlanmış, açık kaynak ve **sütun tabanlı (columnar)** bir veritabanıdır.

Sütun tabanlı depolamayı bir tablo üzerinden düşünelim. Geleneksel, yani satır tabanlı bir veritabanı her satırı diskte bir arada tutar: önce birinci log'un bütün alanları, sonra ikinci log'un bütün alanları. Sütun tabanlı bir veritabanı ise her sütunu ayrı tutar: bütün zaman damgaları bir arada, bütün servis adları bir arada, bütün mesajlar bir arada.

Gözlemlenebilirlik sorgularının çoğu az sayıda sütuna dokunur ama çok sayıda satırı tarar. "Son bir saatte servis başına hata sayısı" sorgusu yalnızca zaman, servis adı ve seviye sütunlarını okur. Sütun tabanlı bir veritabanı bu sorgu sırasında mesaj metinlerine hiç dokunmaz. Ayrıca aynı sütundaki değerler birbirine benzediği için (aynı servis adı binlerce kez tekrar eder) veri çok iyi sıkışır.

ClickHouse belgeleri, gözlemlenebilirlik verisinde en az 10 kat sıkıştırma, terabaytlarca olay üzerinde saniyenin altında arama ve günde milyarlarca kayıt alabilme gibi değerlerden söz ediyor. Bunlar üreticinin kendi ifadeleri. Bölüm 16'da sıkıştırma oranını kendi verimiz üzerinde ölçeceğiz. Bizim için şimdilik önemli olan üç özellik var:

- **Hız:** Çok sayıda satırı birkaç sütun üzerinden taramak, ClickHouse'un en iyi yaptığı iştir.
- **Sıkıştırma:** Aynı veri daha az yer kaplar, dolayısıyla daha uzun süre saklanabilir.
- **SQL:** Sorgular yeni bir dil öğrenmeden, standart SQL'e çok yakın bir dille yazılır. Arayüzün yetmediği yerde doğrudan veritabanına inebilirsiniz.

Bir sonraki bölümde ClickHouse'un etrafına kurulan parçalarla, yani ClickStack'in kendisiyle tanışacağız.

## Özet

- **İzleme** önceden bilinen soruları takip eder. **Gözlemlenebilirlik**, daha önce düşünülmemiş soruları yeni kod yazmadan sorabilmektir.
- Dört temel telemetri sinyali vardır: **log** (ne oldu?), **metrik** (genel durum ne?), **trace** (istek nerede zaman harcadı?) ve **oturum kaydı** (kullanıcı ne gördü?).
- Trace'ler **span**'lerden oluşur ve bir trace'in bütün span'leri ortak bir **trace kimliği** taşır.
- Sinyallerin asıl değeri **birbirine bağlandıklarında** ortaya çıkar. Trace kimliği taşıyan bir log'dan ilgili trace'e doğrudan geçilebilir.
- **Geniş olay**, bir iş birimine dair bütün bilgiyi tek kayıtta toplar. **Kardinalite**, bir alanın kaç farklı değer alabildiğidir.
- ClickHouse; sütun tabanlı yapısı, sıkıştırması ve SQL desteğiyle bu tür veriler için uygun bir temeldir.

## Kendinizi sınayın

1. İzleme ile gözlemlenebilirlik arasındaki farkı bir cümleyle açıklayın.
2. "Saat 14:00'ten beri ödeme servisinde hata oranı arttı" bilgisi büyük olasılıkla hangi sinyalden gelir? "Hangi müşterilerin ödemesi başarısız oldu?" sorusunun cevabını hangi sinyallerde ararsınız?
3. Trace ile span arasındaki ilişki nedir?
4. `musteri.id` ve `http.method` alanlarından hangisinin kardinalitesi yüksektir? Bu neden önemlidir?
5. "Son bir saatte servis başına hata sayısı" sorgusu, sütun tabanlı bir veritabanında neden hızlı çalışır?
