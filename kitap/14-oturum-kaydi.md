# Bölüm 14 — Oturum Kaydı: Kullanıcının Gözünden Bakmak

Şimdiye kadar sistemi hep sunucu tarafından izledik. Log'lar, trace'ler ve metrikler, istek sunucuya ulaştıktan sonra olanları anlatıyor. Bazı sorunlar ise hiç sunucuya ulaşmaz. Bir düğmeye basılır, tarayıcıdaki JavaScript hata verir ve hiçbir şey olmaz. Sunucu log'larında tek satır görünmez. Müşteri hizmetlerine gelen şikâyet de genellikle şöyledir: "Kupon düğmesine bastım, hiçbir şey olmadı."

**Oturum kaydı** (session replay) bu tür sorunlar için var. Kullanıcının tarayıcısında olanları, yani tıklamaları, yazdıklarını, sayfadaki değişiklikleri, konsol mesajlarını, ağ isteklerini ve hataları kaydeder. Sonra bunları ClickStack arayüzünde bir video gibi oynatır. Kullanıcının omzunun üstünden bakıyormuş gibi olursunuz.

**Bu bölümde:**

- Oturum kaydının nasıl çalıştığını ve neden video olmadığını,
- Bir web sayfasına ClickStack tarayıcı SDK'sını eklemeyi,
- API anahtarını tarayıcıya vermeden telemetri göndermeyi,
- Kayıtları izlemeyi, aramayı ve hatalara atlamayı,
- Bir tıklamadan veritabanı sorgusuna kadar uzanan trace'i,
- Maskelemeyi ve kişisel verilerin korunmasını öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-14-oturum/`

## 14.1 Video değil, tarif

"Kayıt" kelimesi akla ekran videosunu getiriyor, ama oturum kaydı video çekmez. Video hem çok yer kaplar hem de içinde arama yapılamaz. Bunun yerine **rrweb** adlı açık kaynak kütüphane kullanılır:

1. Sayfa açıldığında, sayfanın HTML yapısının (DOM) tam bir kopyası alınır.
2. Sonra yalnızca **değişiklikler** kaydedilir: "Şu düğmeye tıklandı", "şu paragrafın metni değişti", "fare şuraya gitti", "şu kutuya bir karakter yazıldı".
3. Oynatma sırasında ilk kopya yeniden kurulur ve değişiklikler sırayla uygulanır.

Bir satranç maçını kaydetmeye benzer. Her hamlede tahtanın fotoğrafını çekmezsiniz. Başlangıç dizilişini ve hamleleri yazarsınız, maçı istediğiniz zaman yeniden oynatırsınız. Bu yüzden oturum kayıtları küçüktür. Birazdan ölçeceğiz.

ClickStack oturum kayıtlarını ayrı bir tabloda, `hyperdx_sessions` tablosunda saklar. Her rrweb olayı bir satırdır. Bölüm 3'te arayüzün otomatik oluşturduğu dört kaynaktan biri olan **Sessions** kaynağı bu tabloya bakar.

## 14.2 Hangi SDK?

Oturum kaydı için sunucu tarafındaki SDK'lar yetmez, tarayıcıda çalışan bir SDK gerekir. Burada küçük bir kafa karışıklığıyla karşılaştık:

- ClickStack belgelerinin oturum kaydı sayfası örneklerde eski **`@hyperdx/browser`** paketini kullanıyor.
- Tarayıcı SDK'sı sayfası ise yeni **`@clickhouse/clickstack-browser`** paketini öneriyor. Eski paketi yalnızca uyumluluk sorunu yaşarsanız geçici çözüm olarak anıyor.

Yeni paket, OpenTelemetry'nin resmî tarayıcı SDK'sı üzerine kurulu. Bu kitapta onu kullanıyoruz: `@clickhouse/clickstack-browser` 1.2.1. İki paketin ayar adları farklı (`url` yerine `endpoint`, `service` yerine `serviceName`). Bu yüzden internette bulduğunuz örneklerin hangi pakete ait olduğuna dikkat edin.

> **Not:** Yeni SDK'nın 2.49.0 ile uyumlu olduğunu deneyerek doğruladık. SDK her kayda `session.id` özniteliğini ekliyor, rrweb olaylarını da `rr-web.event` özniteliğiyle işaretliyor. ClickStack'in Collector'ı bu öznitelikli kayıtları `hyperdx_sessions` tablosuna yönlendiriyor. Collector, eski SDK'nın kullandığı `rum.sessionId` özniteliğini de `session.id`'ye kopyalıyor. Yani iki SDK da çalışır, ama ikisini aynı sayfada birlikte kullanmayın.

## 14.3 Kitapçı'ya bir vitrin

Kitapçı uygulamamızın şimdiye kadar bir tarayıcı arayüzü yoktu, her şeyi `curl` ile yaptık. Bu bölümde ona küçük bir web sayfası ekliyoruz: **vitrin**. Sayfada kitap listesi, "Ayrıntı" ve "Satın al" düğmeleri, bir kupon kutusu, bir rapor düğmesi ve bir bülten formu var.

Mimari şöyle:

```text
Tarayıcı ──► localhost:8090 (Nginx, vitrin)
               ├── /            statik sayfa ve uygulama.js
               ├── /api/...  ──► web:3000      (Bölüm 7'deki Node.js servisi)
               └── /otel/... ──► clickstack:4318 (OTLP/HTTP, API anahtarı burada eklenir)
```

İki önemli karar var:

**API anahtarı tarayıcıya gitmez.** Tarayıcıdaki kodu herkes görebilir. Anahtarı `init` çağrısına yazarsanız, sayfanızı açan herkes onu okuyup ClickStack'inize istediği veriyi gönderebilir. Bunun yerine SDK telemetriyi aynı adresteki `/otel/` yoluna gönderiyor. Nginx de isteği ClickStack'e iletirken `authorization` başlığını kendisi ekliyor (`vitrin/default.conf.template`):

```nginx
location /otel/ {
  proxy_pass http://clickstack:4318/;
  proxy_set_header authorization "${CLICKSTACK_API_KEY}";
  client_max_body_size 10m;
}
```

`${CLICKSTACK_API_KEY}`, resmî Nginx imajının şablon özelliğiyle container başlarken ortam değişkeninden doldurulur.

**Her şey aynı adreste.** Sayfa, API ve telemetri adresi aynı kökene (`localhost:8090`) ait. Böylece tarayıcının CORS kısıtlamalarıyla uğraşmıyoruz. Telemetriyi doğrudan `localhost:4318`'e göndermek isteseydik, ClickStack'in Collector'ında CORS ayarı yapmamız gerekirdi.

> **Not:** Nginx vekili bir saldırganın sahte veri göndermesini engellemez. `/otel/` yolu herkese açık, isteyen oraya istek atabilir. Engellediği şey, anahtarın çalınıp başka bir yerden, sizin haberiniz olmadan kullanılmasıdır. Gerçek bir sistemde bu yola istek sınırı (rate limit) koymak iyi bir fikirdir.

SDK'yı başlatan kod, `vitrin/src/uygulama.js` dosyasının en başında:

```javascript
import { init, setUser, recordException } from '@clickhouse/clickstack-browser';

init({
  endpoint: '/otel',          // Aynı adresteki Nginx, isteği API anahtarını ekleyerek ClickStack'e iletir
  serviceName: 'kitapci-arayuz',
  serviceVersion: '1.0.0',
  environment: 'gelistirme',
  console: 'info',            // console.log dahil, info ve üstü seviyeleri kaydet
  maskAllText: false,         // Sayfadaki metinler kayıtta görünsün (kişisel veri içermiyor)
  // maskAllInputs varsayılan olarak true: form alanlarına yazılanlar kayıtta maskelenir
});
```

Ayarlar:

- **`endpoint`**: SDK bu adrese `/v1/traces` ve `/v1/logs` ekler. Oturum kayıtları da log olarak gider.
- **`serviceName`, `serviceVersion`, `environment`**: Bölüm 4'teki kaynak öznitelikleri. Tarayıcı tarafı ayrı bir servis gibi görünür.
- **`console`**: Varsayılan değer `'error'`, yani yalnızca `console.error` kaydedilir. Biz `console.log` mesajlarını da görmek için `'info'` seçtik.
- **`maskAllText`**: Varsayılan değeri `true`. Sayfadaki bütün metinler kayıtta yıldızla gizlenir. Bizim sayfamızda kişisel veri yok, bu yüzden kapattık. 14.9'da varsayılan hâlini göreceğiz.

Sayfada bilerek bırakılmış bir hata var. Kupon kutusu boşken **Uygula**'ya basılırsa:

```javascript
document.getElementById('kupon-uygula').addEventListener('click', () => {
  const kutu = document.getElementById('kupon');
  const kupon = kutu.value || null;
  const kod = kupon.trim().toUpperCase();   // kupon null ise burada hata fırlar
  goster(`${kod} kuponu uygulandı.`);
});
```

`kupon` değişkeni `null` olur ve `.trim()` çağrısı `TypeError` fırlatır. Kullanıcı açısından düğme hiçbir şey yapmaz. Sunucuya da hiçbir istek gitmez.

**Satış raporu** düğmesi de bilerek sabırsız yazıldı. Rapor yarım saniyede gelmezse vazgeçiyor ve hatayı `recordException` ile kendisi kaydediyor:

```javascript
try {
  const cevap = await api('/rapor', { signal: AbortSignal.timeout(500) });
  ...
} catch (hata) {
  recordException(hata, { 'app.islem': 'rapor' });
  goster('Rapor şu an alınamıyor.', true);
}
```

Bölüm 6'daki katalog servisinin rapor uç noktası 0,5 ile 1,5 saniye sürüyor, bu yüzden bu istek neredeyse her zaman zaman aşımına uğrar. Yakalanmamış hataları SDK kendiliğinden kaydeder. Sizin `try`/`catch` ile yakaladığınız hataları ise kaydetmez, onlar için `recordException` gerekir.

Vitrini başlatın. Bölüm 9'daki yığının (`web`, `katalog`, PostgreSQL) çalışıyor olması gerekiyor:

```bash
cd ornekler/bolum-14-oturum
export CLICKSTACK_API_KEY=...
docker compose up -d --build
```

İmaj iki aşamada oluşur. Önce bir Node.js container'ı, `esbuild` ile `uygulama.js`'yi SDK'yla birlikte tek bir dosyada paketler. Sonra bu dosya Nginx imajına kopyalanır. Paketlenmiş dosya 236 KB tutuyor, gzip ile sıkıştırıldığında 73 KB. Bunun neredeyse tamamı SDK ve rrweb. Sayfanıza bu kadar ek yük bindiğini bilmekte fayda var.

## 14.4 Bir müşteri gibi gezinmek

Tarayıcınızda `http://localhost:8090` adresini açın ve şunları yapın:

1. İnce Memed'in **Ayrıntı** düğmesine basın.
2. Sağ üstteki **Giriş yap**'a basın.
3. Kürk Mantolu Madonna'yı **Satın al**ın.
4. Sefiller'i **Satın al**ın. Sefiller'in stoku Bölüm 13'te tükenmişti, "Bu kitap stokta kalmadı" mesajını görmelisiniz.
5. Bülten kutusuna bir e-posta yazıp **Kaydol**'a basın.
6. Kupon kutusunu boş bırakıp **Uygula**'ya basın. Hiçbir şey olmaz.
7. **Satış raporu**'na basın. "Rapor şu an alınamıyor" mesajı çıkar.

Kitapta bu gezintiyi tekrarlanabilir olsun diye bir Playwright betiğiyle yaptık (`araclar/ekran-goruntusu/bolum-14-kullanici.js`). Betik tarayıcının konsolunu da ekrana yazıyor:

```text
[tarayıcı log] 5 kitap listelendi
[tarayıcı log] Satış tamamlandı: kitap 3
[tarayıcı error] Failed to load resource: the server responded with a status of 409 (Conflict)
[tarayıcı warning] Satış başarısız: kitap 5, HTTP 409
[sayfa hatası] Cannot read properties of null (reading 'trim')
localStorage:
opentelemetry-session={"id":"b6e56c5357f081dac219044d6a86a50f","startTimestamp":1797815994978}
```

Son satıra dikkat edin. SDK, oturum kimliğini tarayıcının `localStorage`'ında saklıyor. Kullanıcı aynı sitede başka bir sekme açarsa ya da sayfayı yenilerse aynı oturum devam eder. SDK belgelerine göre bir oturum en fazla 4 saat sürer ve 15 dakika hareketsizlikten sonra kapanır.

Gezintiyi bir de giriş yapmadan tekrarladık (`TRACE_GIRIS=0`). Elimizde biri giriş yapmış, biri anonim iki oturum var.

## 14.5 Tarayıcıdan neler geldi?

ClickHouse'a bakalım. Giriş yapan kullanıcının 14 saniyelik oturumundan üç tabloya veri geldi.

**`hyperdx_sessions`**: rrweb olayları.

```sql
SELECT count() AS olay, formatReadableSize(sum(length(Body))) AS boyut
FROM hyperdx_sessions WHERE LogAttributes['session.id'] = 'b6e56c5357f081dac219044d6a86a50f'
```

```text
┌─olay─┬─boyut─────┐
│   68 │ 18.44 KiB │
└──────┴───────────┘
```

68 olay, 18 KB. İlk olay sayfanın tam kopyası, gerisi değişiklikler. Bu, sıkıştırılmamış JSON boyutu. ClickHouse diskte bunu ayrıca sıkıştırır. Bizim sayfamız çok sade. Çok hareketli, sürekli değişen sayfalarda (canlı grafikler, animasyonlar) olay sayısı ve boyut çok daha fazla olur.

**`otel_logs`**: Konsol mesajları, hatalar ve tarayıcı olayları. Hangi parçanın ne gönderdiğini `ScopeName` sütunu söylüyor:

| Kapsam | Satır | Ne kaydediyor? |
|---|---|---|
| `user-action` | 7 | Her tıklama: hangi öğe (CSS seçicisi), sayfanın neresi |
| `resource-timing` | 6 | Yüklenen her dosyanın ve isteğin zamanlaması |
| `console` | 3 | `console.log` ve `console.warn` mesajları |
| `web-vitals` | 3 | Sayfa hız ölçümleri (TTFB, FCP, LCP) |
| `navigation`, `navigation-timing` | 2 | Sayfa açılışı ve süreleri |
| `errors` | 1 | Yakalanmamış `TypeError` |
| `clickstack-browser` | 1 | `recordException` ile kaydettiğimiz `TimeoutError` |

**Web vitals**, Google'ın sayfa deneyimi için tanımladığı ölçümlerdir. Bizim oturumda LCP (sayfanın en büyük öğesinin görünme süresi) 44 ms ve `good` olarak derecelendirilmiş. Yerel bir ağda, sade bir sayfada şaşırtıcı değil.

**`otel_traces`**: Tarayıcının yaptığı her `fetch` isteği bir span. Bu oturumda 4 span var. Hepsinde `session.id` özniteliği bulunuyor. Giriş yaptıktan sonrakilerde `user.id`, `user.email` ve `user.name` de var. Bunları **Giriş yap** düğmesindeki `setUser` çağrısı ekledi:

```javascript
setUser({ id: 'musteri-42', name: 'Ayşe', email: 'ayse@example.com' });
```

> **Dikkat:** Sayfa açılır açılmaz yapılan ilk istek, yani kitap listesini getiren `GET /api/`, tarayıcı span'ları arasında yok. Arka uçtaki `web` servisi bu isteği almış ve kaydetmiş, ama kök span olarak, yani tarayıcıyla bağı olmadan. Nedeni SDK belgelerinde yazıyor: `init` eşzamansız çalışır ve hemen ardından yapılan istekler yakalanmayabilir. Bizim kodumuz `init`'ten hemen sonra `kitaplariYukle()` çağırıyor. Sayfa açılışındaki istekleri mutlaka izlemek istiyorsanız, SDK'yı ayrı ve önce yüklenen bir dosyada başlatın.

## 14.6 Client Sessions sayfası

Sol menüden **Client sessions**'a gidin:

![Client Sessions sayfası: iki oturum](gorseller/bolum-14/01-oturum-listesi.png)

İki oturum görünüyor. Giriş yapan kullanıcının oturumu e-posta adresiyle (`ayse@example.com`), diğeri **Anonymous Session** ve oturum kimliğiyle listeleniyor. Oturumlar e-postayla adlandırılıyor. Denemelerimizde `setUser`'a yalnızca `id` ve `name` verdiğimizde oturum yine "Anonymous Session" olarak göründü.

Her satırdaki **4 Events** ve **2 Errors**, oturumdaki trace span'larının, yani ağ isteklerinin sayısı. Hatalı olanlar 409 dönen satın alma ve zaman aşımına uğrayan rapor isteği.

Üstteki arama kutusu, oturumların span'ları üzerinde arama yapar. Örneğin:

| Arama | Sonuç |
|---|---|
| `SpanAttributes.user.email:"ayse@example.com"` | Yalnızca Ayşe'nin oturumu |
| `SpanAttributes.http.response.status_code:409` | 409 alan iki oturum |
| `StatusCode:Error` | Hatalı isteği olan oturumlar |

"Satın alırken hata alan bütün kullanıcılar" gibi sorular bu aramayla cevaplanır. Bir ayrıntıya dikkat edin: Arama yaptığınızda satırdaki **Events**, **Duration** ve **Started on** değerleri yalnızca eşleşen span'lara göre hesaplanıyor. `SpanAttributes.http.response.status_code:409` aramasında oturumlar "1 Events, Duration 00:00:00" olarak göründü. Oturumun gerçek süresini aramasız listede görürsünüz.

## 14.7 Oynatıcı

Ayşe'nin oturumuna tıklayın. Sağda oynatıcı, solda olay listesi açılır. Listede **Highlighted** modu seçili: Yalnızca sayfa açılışı, hatalar ve hatalı istekler görünüyor. Kupon hatasının saatine (▷ işaretli saat) tıklayın. Oynatıcı tam o ana gider:

![Oynatıcı, kupon hatasının olduğu anda](gorseller/bolum-14/02-oynatici.png)

Şimdi müşterinin gördüğünü görüyoruz. Ekranda hâlâ bir önceki işlemin mesajı, "Bültene kaydoldunuz." duruyor. Kupon düğmesine basılmış ama ekranda hiçbir şey değişmemiş. Müşteri hizmetlerine gelen "Düğmeye bastım, hiçbir şey olmadı" şikâyeti tam olarak bu.

Oynatıcının altındaki kırmızı çizgiler hataların zaman çizelgesindeki yerini gösteriyor. **Skip Idle**, kullanıcının hiçbir şey yapmadığı aralıkları atlar. **Speed** oynatma hızını değiştirir. Uzun oturumlarda ikisi de çok zaman kazandırır.

**All Events** moduna geçtiğinizde her şey listelenir:

![All Events: tıklamalar, istekler, konsol mesajları](gorseller/bolum-14/03-tum-olaylar.png)

Liste, oturumun hikâyesini adım adım anlatıyor: `console.log` "5 kitap listelendi", **Clicked button**, `200 GET /api/kitap/1`, **Clicked button** `#giris`... Kupon düğmesinin satırı **Clicked button** `#kupon-uygula`, hemen altında aynı saniyede `TypeError`. Neden-sonuç ilişkisi kendiliğinden ortaya çıkıyor.

Tıklama satırlarında, tıklanan öğe bir CSS seçicisiyle gösteriliyor. `#giris` gibi kimliği olan öğeler kolay okunuyor. Kimliği olmayanlarda `li:nth-child(5) > div:nth-child(2) > button:nth-child(2)` gibi uzun ifadeler çıkıyor, "beşinci kitabın ikinci düğmesi" demek. Önemli düğmelere `id` vermek, kayıtları okumayı kolaylaştırır.

Bir olayın saatine değil de metnine tıklarsanız ayrıntısı açılır. `TypeError` satırına tıklayın:

![Hata ayrıntısı: istisna türü, mesajı ve konumu](gorseller/bolum-14/04-hata-ayrintisi.png)

İstisnanın türü, mesajı ve yığın izi (stack trace) burada. Konum `uygulama.js:65:1084` olarak görünüyor: 65. satırın 1084. karakteri. esbuild kodu küçülttüğü (minify) için satırlar çok uzun, değişken adları kısaltılmış. Hatanın hangi fonksiyonda olduğunu bulmak için ya küçültülmemiş koda ya da bir kaynak haritasına (source map) ihtiyacınız olur. Bizim örneğimizde `HTMLButtonElement.<anonymous>` bilgisi, hatanın bir düğmenin tıklama işleyicisinde olduğunu söylüyor. Oynatıcı da hangi düğme olduğunu gösterdiği için hatayı bulmak zor değil.

## 14.8 Tıklamadan veritabanına

Geri dönüp `409 POST` satırının metnine tıklayın. Açılan şey bir trace:

![Tıklamadan veritabanına uzanan trace](gorseller/bolum-14/05-tiklamadan-veritabanina.png)

Bölüm 7'de gördüğümüz dağıtık izleme, artık kullanıcının tıklamasından başlıyor:

- **Triggered by: Clicked li:nth-child(5) > ...**: Sefiller'in "Satın al" düğmesine tıklama
- **kitapci-arayuz POST**: Tarayıcının yaptığı istek, 20 ms
- **web POST /sepet/:id**: Node.js servisi
- **katalog GET /kitaplar/...**, **SELECT**: Kitap bilgisi
- **katalog POST .../satin-al**, **stok düş**, **UPDATE**: Stok düşme denemesi
- **katalog Stokta kalmadı: kitap 5**: Bölüm 6'daki uyarı log'u
- **web Satın alma tamamlanamadı**: Node.js servisinin log'u

Tarayıcı ile arka uç nasıl birleşti? SDK, sayfanın kendi adresine giden her isteğe `traceparent` başlığını ekler. Nginx bu başlığı olduğu gibi `web` servisine iletir. `web` servisi de Bölüm 7'den beri bu başlığı okuyup trace'i sürdürüyor. Biz hiçbir şey yapmadık. Sayfa ve API aynı adreste olduğu için bu kendiliğinden oldu.

API'niz başka bir adresteyse (örneğin `api.kitapci.com`), SDK'ya `traceOrigins: ['https://api.kitapci.com']` ayarıyla bu adrese de başlık eklemesini söylemeniz gerekir. O API'nin CORS ayarlarında da `traceparent`, `tracestate` ve `baggage` başlıklarına izin verilmelidir. Aksi hâlde tarayıcı isteği engeller.

Rapor isteğinin trace'i de ilginç bir şey gösteriyor:

```text
┌─ServiceName────┬─SpanName────────┬───ms─┐
│ kitapci-arayuz │ GET             │  500 │
│ web            │ GET /rapor      │  500 │
│ web            │ request handler │  500 │
│ web            │ GET             │ 1302 │
│ katalog        │ GET /yavas      │ 1301 │
│ katalog        │ SELECT          │ 1296 │
└────────────────┴─────────────────┴──────┘
```

Tarayıcı 500 ms sonra vazgeçti. Nginx bağlantıyı kapattı, `web` servisinin span'ı da 500 ms'de bitti. Ama `web`'in kataloğa yaptığı istek ve kataloğun veritabanı sorgusu 1,3 saniye boyunca devam etti. Kimsenin beklemediği bir sonuç için sunucular çalışmayı sürdürdü. Yalnızca arka uca bakarak bunu fark etmek zordur. Uçtan uca trace ise bu boşa giden işi açıkça gösteriyor. Çözüm, iptal edilen isteğin arka uçta da iptal edilmesi (Node.js'te `AbortController` ile alt isteği kesmek gibi). Bu kitabın konusu değil, ama sorunu görmek çözümün yarısıdır.

## 14.9 Trace'ten oturuma

Bağlantı ters yönde de çalışır. Bir arka uç hatasından başlayıp kullanıcının ne yaptığını görebilirsiniz. **Search** sayfasında Traces kaynağını seçin ve şunu arayın:

```text
ServiceName:"web" SpanName:"POST /sepet/:id" SpanAttributes.http.response.status_code:409
```

Bir satıra tıklayıp trace ayrıntısında **Session Replay** sekmesini açın:

![Arka uçtaki bir hatadan oturum kaydına](gorseller/bolum-14/07-trace-ten-oturuma.png)

Oynatıcı, o isteğin yapıldığı ana (1:22:53) konumlanmış olarak açıldı. Arka uçtaki `web` span'ında `session.id` yok. Bu bilgi aynı trace'teki tarayıcı span'ında. Tarayıcıdan gelmeyen bir trace'te, örneğin `curl` ile yapılan bir istekte, bu sekmenin gösterecek bir kaydı olmaz. Bu ekran görüntüsündeki oturum, giriş yapmadan gezen anonim kullanıcının oturumu. Ekranın neden yıldızlarla dolu olduğunu şimdi konuşalım.

## 14.10 Gizlilik: Neyi kaydetmemeli?

Oturum kaydı güçlü bir araç, bu yüzden tehlikeli de olabilir. Kullanıcının ekranında gördüğü her şey, yazdığı her şey kaydedilebilir: adı, adresi, kart numarası, sağlık bilgisi. Bu veriler bir kez ClickHouse'a yazıldığında, ClickStack'e erişimi olan herkes onları görebilir.

Anonim oturumu, `maskAllText: false` satırını silip SDK'nın varsayılan ayarlarıyla ürettik:

![Varsayılan maskeleme: metinler yıldızlarla gizlenmiş](gorseller/bolum-14/06-maskeli-oturum.png)

Bütün metinler yıldızla değiştirilmiş: kitap adları, fiyatlar, düğme yazıları. Sayfanın yapısı ve kullanıcının nereye tıkladığı hâlâ anlaşılıyor, ama içerik okunamıyor. Varsayılan ayar en güvenli olanı: SDK, siz aksini söylemedikçe hiçbir metni açık kaydetmiyor.

Form alanları (`maskAllInputs`) ise iki oturumda da maskeli, çünkü bu ayarı değiştirmedik. Ayşe'nin bülten kutusuna yazdığı e-posta, ClickHouse'a şöyle yazılmış:

```text
{"type":3,"data":{"source":5,"text":"*","isChecked":false,"userTriggered":true,"id":51},...}
{"type":3,"data":{"source":5,"text":"**","isChecked":false,"userTriggered":true,"id":51},...}
{"type":3,"data":{"source":5,"text":"***","isChecked":false,"userTriggered":true,"id":51},...}
```

Her tuş vuruşu bir olay, ama metin yıldızlarla gelmiş. `hyperdx_sessions` tablosunda `ayse@example.com` metnini aradığımızda hiçbir satır bulamadık. Maskeleme tarayıcıda, veri gönderilmeden önce yapılıyor.

Yine de maskelemenin sınırları var. Denemelerimizde ve belgelerde şunları gördük:

- **Uzunluk görünür.** Yıldızların sayısı, yazılan metnin uzunluğunu ele verir. Bir PIN kodunun 4 haneli olduğu anlaşılabilir.
- **Yer tutucular (placeholder) maskelenmez.** Maskeli oturumda kupon kutusunun `KITAP10` ve e-posta kutusunun `ornek@eposta.com` yer tutucuları açıkça görünüyor. Belgelere göre bağlantı adresleri ve onay kutularının durumu da maskelenmiyor.
- **`setUser` maskelenmez.** Ayşe'nin e-postası, kullanıcı bilgisi olarak bütün span'lara ve log'lara açıkça eklendi. Oturum listesinde de görünüyor.
- **Konsol mesajları ve hata metinleri maskelenmez.** `console.log` ile bir müşterinin adını yazdırırsanız, o ad olduğu gibi kaydedilir.

Bir öğeyi kayıttan tamamen çıkarmak için ona `rr-block` sınıfını verin. rrweb belgelerine göre o öğenin içeriği hiç kaydedilmez, oynatmada yerinde aynı boyutta boş bir alan görünür:

```html
<div class="rr-block">Kart numarası: 4111 ...</div>
```

`maskAllText: false` kullanıp yalnızca bazı metinleri gizlemek isterseniz `rr-mask` sınıfı da var. Ödeme sayfası gibi bütünüyle hassas bir sayfada ise kaydı `pauseReplay()` ile durdurup sonra `resumeReplay()` ile sürdürebilirsiniz. Bu arada trace ve log'lar gelmeye devam eder.

> **Dikkat:** Oturum kaydı, kişisel veri işlemenin ta kendisidir. Türkiye'de KVKK, Avrupa Birliği'nde GDPR bu konuda kurallar koyar. Kullanıcıları bilgilendirmek, gerekiyorsa açık rıza almak ve verileri ne kadar süre sakladığınızı belirlemek sizin sorumluluğunuzdadır. Oturum kaydını açmadan önce şirketinizin hukuk ve bilgi güvenliği ekipleriyle konuşun. Saklama süresini Bölüm 16'da TTL ile nasıl ayarlayacağımızı göreceğiz.

## 14.11 Ne zaman işe yarar?

Oturum kaydı her soruna çözüm değil. Bir arka uç servisinin neden yavaşladığını anlamak için trace'ler ve metrikler daha uygun. Oturum kaydı şu durumlarda parlar:

- **"Çalışmıyor" şikâyetleri.** Kullanıcının ne yaptığını tarif etmesini beklemek yerine ne yaptığını izlersiniz.
- **Yalnızca tarayıcıda olan hatalar.** Kupon örneğindeki gibi, sunucuya hiç ulaşmayan sorunlar.
- **Arayüz tasarımı sorunları.** Kullanıcılar bir düğmeyi bulamıyor, bir formu yarıda bırakıyor ya da bir yere üst üste tıklıyorsa (buna "öfke tıklaması" denir) bunu kayıtlarda görürsünüz.
- **Uçtan uca hata ayıklama.** Bir tıklamanın veritabanına kadar ne yaptığını tek ekranda görmek.

## Temizlik

Vitrini kapatabilirsiniz. Sonraki bölümlerde kullanmayacağız.

```bash
cd ornekler/bolum-14-oturum && docker compose down
```

## Özet

- Oturum kaydı video çekmez. rrweb ile sayfanın ilk hâlini ve sonraki değişiklikleri kaydeder, oynatırken yeniden kurar. 14 saniyelik oturumumuz 68 olay ve 18 KB tuttu.
- Kitapta yeni `@clickhouse/clickstack-browser` SDK'sını kullandık. Eski `@hyperdx/browser` ile ayar adları farklı.
- API anahtarını tarayıcıya koymayın. Aynı adresteki bir vekil (Nginx) anahtarı ekleyerek telemetriyi iletebilir. Bu, CORS sorununu da ortadan kaldırır.
- SDK oturum kaydının yanında tıklamaları, konsol mesajlarını, hataları, sayfa hız ölçümlerini ve `fetch` isteklerini de gönderir. Yakalanan hatalar için `recordException` gerekir.
- Aynı adrese giden isteklere `traceparent` kendiliğinden eklenir. Trace, kullanıcının tıklamasından veritabanına kadar uzanır. Başka adresteki API'ler için `traceOrigins` ve CORS ayarı gerekir.
- `init` eşzamansızdır. Sayfa açılır açılmaz yapılan istekler yakalanmayabilir.
- Metinler ve form alanları varsayılan olarak maskelenir. Yer tutucular, metin uzunlukları, `setUser` bilgileri ve konsol mesajları maskelenmez. Oturum kaydı kişisel veri işlemektir, hukuki boyutunu baştan düşünün.

## Kendinizi sınayın

1. Oturum kaydı neden bir ekran videosundan çok daha az yer kaplar?
2. Bir geliştirici `init({ apiKey: 'abc123', ... })` yazıp kodu canlıya almak istiyor. Ona ne söylersiniz, nasıl bir alternatif önerirsiniz?
3. Ön yüzünüz `www.kitapci.com`, API'niz `api.kitapci.com` adresinde. Tarayıcıdaki istekler arka uç trace'lerine bağlanmıyor. Hangi iki ayarı kontrol edersiniz?
4. Bir müşteri "ödeme sayfasında kart numaramı yazarken kayıt yapılıyor mu?" diye soruyor. Varsayılan ayarlarla neyin kaydedildiğini ve neyin kaydedilmediğini anlatın. Daha fazla güvence için ne yapabilirsiniz?
5. 14.8'deki rapor trace'inde tarayıcı 500 ms'de vazgeçtiği hâlde katalog servisi 1,3 saniye çalıştı. Bu neden bir sorun? Yalnızca arka uç log'larına bakarak bunu fark edebilir miydiniz?
