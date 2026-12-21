# Bölüm 7 — Node.js ve Dağıtık İzleme

Tek bir servisin trace'i yararlıdır, ama trace'lerin asıl gücü birden fazla servis devreye girdiğinde ortaya çıkar. Bir kullanıcının tek bir tıklaması önce bir web sunucusuna, oradan bir API'ye, oradan bir veritabanına ve belki bir ödeme sağlayıcısına gider. Bir şey yavaşladığında hangi halkanın yavaşladığını bilmek isteriz. **Dağıtık izleme (distributed tracing)**, bu yolculuğun tamamını, servis sınırlarını aşarak tek bir trace'te birleştirmektir.

Bu bölümde Kitapçı uygulamamıza Node.js ile yazılmış ikinci bir servis ekleyeceğiz. Bu servis kullanıcı isteklerini karşılayacak ve kitap bilgileri için Bölüm 6'daki Python servisini çağıracak. Sonra iki farklı dilde yazılmış iki servisin, hiçbir ortak kod paylaşmadan aynı trace'e nasıl katıldığını göreceğiz.

**Bu bölümde:**

- Bir Node.js (Express) uygulamasını OpenTelemetry ile enstrümante etmeyi,
- ES modülleriyle (`import`) yazılmış uygulamalardaki önemli bir tuzağı,
- Trace bağlamının servisler arasında nasıl taşındığını: W3C `traceparent` başlığı,
- İki servisi tek bir trace'te ve service map'te görmeyi,
- Node.js'te yapılandırılmış log'ları trace'lere bağlamayı,
- ClickStack'in kendi Node.js SDK'sını öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-07-nodejs/`

| Dosya | Ne yapar? |
|---|---|
| `docker-compose.yml` | Üç servisi birlikte başlatır: web, katalog ve PostgreSQL |
| `web/app.mjs` | Node.js (Express) uygulaması |
| `web/otel.mjs` | OpenTelemetry'yi uygulamadan önce başlatan küçük dosya |
| `web/Dockerfile`, `web/package.json`, `web/package-lock.json` | Paketleme ve sabitlenmiş bağımlılıklar |
| `trafik.sh` | Web servisine karışık istekler gönderir |
| `traceparent-deneme.sh` | Katalog servisine elle hazırlanmış bir trace bağlamı gönderir |

## 7.1 Mimari

Kitapçı artık iki servisten oluşuyor:

```mermaid
flowchart LR
    K[Kullanıcı] -->|HTTP :3000| W[web<br/>Node.js / Express]
    W -->|HTTP :5000| C[katalog<br/>Python / Flask]
    C --> PG[(PostgreSQL)]
```

**web** servisi dışarıya açık olan kapıdır. Dört uç noktası var:

| Uç nokta | Ne yapar? | Katalog'a yaptığı çağrılar |
|---|---|---|
| `GET /` | Ana sayfa: bütün kitaplar | `GET /kitaplar` |
| `GET /kitap/:id` | Tek bir kitap | `GET /kitaplar/:id` |
| `POST /sepet/:id?adet=N` | Sepete ekleyip satın alır | Önce `GET /kitaplar/:id`, sonra N kez `POST /kitaplar/:id/satin-al` |
| `GET /rapor` | Yavaş rapor | `GET /yavas` |

`docker-compose.yml`, Bölüm 6'daki katalog servisini ve veritabanını aynen kullanır. Proje adı (`name: kitapci`) da aynı. Bu yüzden Bölüm 6'nın container'ları çalışıyorsa, bu bölümün `docker compose up` komutu onları yeniden kullanır ve yanlarına web servisini ekler.

> **Not:** Bölüm 4'te `telemetrygen` ile ürettiğimiz servislerden birinin adı `vitrin` idi. Node.js servisimize bu yüzden farklı bir ad, `web` verdik. Aynı adlı iki farklı servisin verileri ClickStack'te birbirine karışır. Gerçek sistemlerde de servis adlarının benzersiz olmasına özen gösterin.

## 7.2 Node.js'te otomatik enstrümantasyon

Node.js'te otomatik enstrümantasyonun merkezinde `@opentelemetry/auto-instrumentations-node` paketi var. Bu paket SDK'yı, OTLP exporter'larını ve popüler kütüphanelerin (Express, HTTP, fetch, pino, PostgreSQL, Redis ve daha onlarcası) enstrümantasyonlarını bir arada getirir.

`package.json` dosyamız:

```json
{
  "name": "web",
  "private": true,
  "type": "module",
  "dependencies": {
    "@opentelemetry/api": "1.10.0",
    "@opentelemetry/auto-instrumentations-node": "0.85.0",
    "express": "5.3.0",
    "pino": "10.4.0"
  }
}
```

`"type": "module"` satırı, uygulamanın **ES modülleri** ile yazıldığını söyler. Yani paketler `require(...)` ile değil, `import ... from ...` ile yüklenir. Modern Node.js uygulamalarının çoğu artık böyle yazılıyor. Bu ayrıntı birazdan önem kazanacak.

`app.mjs` dosyası sıradan bir Express uygulaması. Sepet uç noktası şöyle başlıyor:

```javascript
app.post('/sepet/:id', async (req, res) => {
  const adet = Number(req.query.adet ?? 1);
  const { veri: kitap } = await katalog(`/kitaplar/${req.params.id}`);
  // Elle eklenen bir span: sepet tutarını hesaplamak
  const tutar = tracer.startActiveSpan('sepet tutarı hesapla', (span) => {
    const sonuc = kitap.fiyat * adet;
    span.setAttribute('sepet.adet', adet);
    span.setAttribute('sepet.tutar', sonuc);
    span.end();
    return sonuc;
  });
  ...
```

`katalog()` fonksiyonu Node.js'in yerleşik `fetch`'iyle katalog servisini çağırıyor. Elle eklenen span, Bölüm 6'daki Python örneğinin JavaScript karşılığı. Tek fark: JavaScript'te span'i `span.end()` ile kendimiz kapatıyoruz.

### ES modülleri tuzağı

Node.js'te OpenTelemetry'yi başlatmanın en yaygın yolu, uygulamayı şöyle çalıştırmaktır:

```bash
node --import @opentelemetry/auto-instrumentations-node/register app.mjs
```

Biz de ilk denememizi böyle yaptık. Uygulama çalıştı, trace'ler geldi, ama bir şeyler eksikti:

- Express enstrümante edilmemişti. HTTP sunucu span'lerinin adı `POST /sepet/:id` yerine yalnızca `POST` idi. Bütün POST istekleri tek bir adın altında toplanıyordu.
- pino ile yazdığımız log'ların hiçbiri ClickStack'e ulaşmadı.

Sebebi şu: OpenTelemetry, bir kütüphaneyi enstrümante etmek için o kütüphane **yüklenirken araya girer**. `require` ile yüklenen (CommonJS) modüller için bu kendiliğinden olur. Ama `import` ile yüklenen modüller için Node.js'e ayrıca bir **yükleyici kancası (loader hook)** kaydetmek gerekir. Kanca kaydedilmezse, `import express from 'express'` satırı Express'i OpenTelemetry'ye görünmeden yükler. HTTP ve `fetch` ise Node.js'in yerleşik modülleri olduğu için kancaya ihtiyaç duymadan enstrümante edildi. Bu yüzden sorun ilk bakışta fark edilmiyor.

Çözüm, uygulamadan önce yüklenen küçük bir dosya, `otel.mjs`:

```javascript
// OpenTelemetry'yi uygulamadan önce başlatır. "node --import ./otel.mjs app.mjs" ile kullanılır.
// 1) ES modüllerinin (import ile yüklenen paketlerin) enstrümante edilebilmesi için yükleyici kancası
import { register } from 'node:module';
register('@opentelemetry/instrumentation/hook.mjs', import.meta.url);
// 2) SDK'yı ve otomatik enstrümantasyonları OTEL_* ortam değişkenlerine göre başlat
await import('@opentelemetry/auto-instrumentations-node/register');
```

`Dockerfile`'ın son satırı da buna göre:

```dockerfile
CMD ["node", "--import", "./otel.mjs", "app.mjs"]
```

Bu değişiklikten sonra HTTP span'leri rota şablonuyla (`POST /sepet/:id`) adlandırıldı, Express'in `request handler` span'leri ve pino log'ları geldi.

> **Dikkat:** Bu tuzak sessizdir: Hiçbir hata mesajı görmezsiniz, trace'ler gelir, yalnızca bir kısım bilgi eksiktir. ES modülleriyle yazılmış bir Node.js uygulamasını enstrümante ettiğinizde, ilk iş **span adlarına** ve **log'ların gelip gelmediğine** bakın. Span adları yalnızca `GET`, `POST` gibi HTTP yöntemlerinden oluşuyorsa, web çatınız büyük ihtimalle enstrümante edilmemiştir.

### Ortam değişkenleri

Web servisinin `docker-compose.yml`'deki ayarları, Bölüm 6'daki Python servisininkiyle neredeyse aynı. Ortam değişkenlerinin bütün dillerde ortak olması bu demek:

```yaml
  web:
    build: ./web
    depends_on:
      - katalog
    ports:
      - "127.0.0.1:3000:3000"
    environment:
      KATALOG_URL: http://katalog:5000
      OTEL_SERVICE_NAME: web
      OTEL_RESOURCE_ATTRIBUTES: service.version=1.0.0,deployment.environment.name=gelistirme
      OTEL_EXPORTER_OTLP_ENDPOINT: http://clickstack:4318
      OTEL_EXPORTER_OTLP_PROTOCOL: http/protobuf
      OTEL_EXPORTER_OTLP_HEADERS: authorization=${CLICKSTACK_API_KEY:?CLICKSTACK_API_KEY ayarlı değil}
      OTEL_METRIC_EXPORT_INTERVAL: "10000"
      # Bulut sağlayıcılarını (AWS, GCP, Azure) yoklayan algılayıcıları kapat; yalnızca bunları kullan
      OTEL_NODE_RESOURCE_DETECTORS: env,host,os,process,serviceinstance,container
      # Her TCP bağlantısı ve DNS sorgusu için span üretme
      OTEL_NODE_DISABLED_INSTRUMENTATIONS: net,dns,router
```

Node.js'te varsayılan protokol zaten `http/protobuf`. Yine de açıkça yazdık: Okuyan herkes neyin kullanıldığını bilsin. Son iki değişken Node.js'e özgü:

- **`OTEL_NODE_RESOURCE_DETECTORS`**: Resource attribute'larını kendiliğinden dolduran **algılayıcılar**. Varsayılan değer `all`, yani hepsi. Bu algılayıcılar arasında uygulamanın AWS, Google Cloud ya da Azure'da çalışıp çalışmadığını anlamak için bulut sağlayıcılarının adreslerini yoklayanlar da var. Kendi bilgisayarımızda bu yoklamalar zaman aşımına uğrar ve uygulama başlarken şu uyarı çıkar: `MetadataLookupWarning: received unexpected error = All promises were rejected code = ETIMEDOUT, ENOTFOUND`. Biz yalnızca ortamımıza uyan algılayıcıları seçtik. Bunların doldurduğu attribute'lar arasında `host.name`, `os.type`, `process.runtime.version` ve `container.id` var.
- **`OTEL_NODE_DISABLED_INSTRUMENTATIONS`**: Kapatılacak enstrümantasyonlar. `net` ve `dns`, her TCP bağlantısı ve her DNS sorgusu için ayrı bir span üretir. Bu kadar ayrıntı çoğu zaman gürültüdür. `router` ise Express'in iç yönlendiricisi için Express enstrümantasyonunun ürettiklerine benzer ek span'ler üretiyordu.

> **İpucu:** Hangi enstrümantasyonu kapatacağınıza karar vermenin en iyi yolu, önce hepsi açıkken birkaç trace'e bakmaktır. Bizim ilk denememizde iki adetlik tek bir `POST /sepet` isteği için 17 span oluştu ve bunların üçü `tcp.connect` idi. Kapattıktan sonra 14 span kaldı ve hiçbir değerli bilgi kaybolmadı.

## 7.3 Çalıştıralım

Bölüm 6'daki uygulama çalışıyorsa önce onu durdurmanıza gerek yok. Bu bölümün klasörüne geçip başlatın:

```bash
cd ornekler/bolum-07-nodejs
export CLICKSTACK_API_KEY=<Ingestion API key>
docker compose up -d --build
```

```bash
docker compose logs web
```

```text
web-1  | {"level":30,"time":1797808687023,"pid":1,"hostname":"1ede2b21ae87","msg":"Web servisi 3000 portunda dinliyor"}
```

pino log'ları JSON biçiminde yazar: `level: 30`, pino'da `info` seviyesinin sayısal karşılığıdır. Bir istek gönderelim:

```bash
curl -s -X POST "localhost:3000/sepet/2?adet=2"
```

```text
{"kitap":"Tutunamayanlar","adet":2,"tutar":900,"kalan_stok":19}
```

Sonra `trafik.sh` ile karışık trafik üretelim:

```bash
./trafik.sh 40
```

```text
GET  /                      200
GET  /kitap/99              404
POST /sepet/4?adet=2        200
GET  /kitap/5               200
GET  /kitap/1               200
GET  /kitap/2               200
GET  /kitap/3               200
GET  /rapor                 200
GET  /                      200
...
```

## 7.4 Bir trace, iki servis

Az önceki satın alma isteklerinden birinin trace'ini ClickHouse'ta açalım. Önce web servisindeki son `POST /sepet` isteğinin trace kimliğini bulup bir değişkene koyalım, sonra o trace'in bütün span'lerini listeleyelim:

```bash
T=$(docker exec clickstack clickhouse-client --query "
  SELECT TraceId FROM otel_traces
  WHERE ServiceName = 'web' AND SpanName = 'POST /sepet/:id'
  ORDER BY Timestamp DESC LIMIT 1")

docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT ServiceName, SpanName, SpanKind, round(Duration / 1e6, 1) AS ms, SpanId, ParentSpanId
  FROM otel_traces WHERE TraceId = '$T' ORDER BY Timestamp"
```

```text
    ┌─ServiceName─┬─SpanName───────────────────────────────┬─SpanKind─┬───ms─┬─SpanId───────────┬─ParentSpanId─────┐
 1. │ web         │ POST /sepet/:id                        │ Server   │ 30.2 │ 6dbf692c17affa7c │                  │
 2. │ web         │ request handler                        │ Internal │ 30.1 │ ea523202e1e57d36 │ 6dbf692c17affa7c │
 3. │ web         │ GET                                    │ Client   │  6.4 │ 4b34d811a68a9374 │ ea523202e1e57d36 │
 4. │ katalog     │ GET /kitaplar/<int:kitap_id>           │ Server   │  5.6 │ 028093d35f81e4c0 │ 4b34d811a68a9374 │
 5. │ katalog     │ SELECT                                 │ Client   │  0.6 │ 2a47d88afcc9f375 │ 028093d35f81e4c0 │
 6. │ web         │ POST                                   │ Client   │ 12.6 │ a905ee79a533c18f │ ea523202e1e57d36 │
 7. │ web         │ sepet tutarı hesapla                   │ Internal │    0 │ d9b9d889b359d324 │ ea523202e1e57d36 │
 8. │ katalog     │ POST /kitaplar/<int:kitap_id>/satin-al │ Server   │   12 │ 3ee29f7b4fbe10b2 │ a905ee79a533c18f │
 9. │ katalog     │ stok düş                               │ Internal │ 11.7 │ a42a46ca931af9a9 │ 3ee29f7b4fbe10b2 │
10. │ katalog     │ UPDATE                                 │ Client   │  1.3 │ e743a2f0916442ff │ a42a46ca931af9a9 │
11. │ web         │ POST                                   │ Client   │  9.2 │ 25179d6415a5de61 │ ea523202e1e57d36 │
12. │ katalog     │ POST /kitaplar/<int:kitap_id>/satin-al │ Server   │  8.5 │ a8e191371c4fe298 │ 25179d6415a5de61 │
13. │ katalog     │ stok düş                               │ Internal │  8.2 │ a7598cc082ac4c74 │ a8e191371c4fe298 │
14. │ katalog     │ UPDATE                                 │ Client   │  0.7 │ 8cf4f3080d60cc7e │ a7598cc082ac4c74 │
    └─────────────┴────────────────────────────────────────┴──────────┴──────┴──────────────────┴──────────────────┘
```

Satır 3 ile satır 4'e dikkatle bakın. Satır 3, `web` servisinin katalog'a gönderdiği `GET` isteğinin **Client** span'i. SpanId'si `4b34d811a68a9374`. Satır 4, `katalog` servisinin o isteği karşılayan **Server** span'i. ParentSpanId'si de `4b34d811a68a9374`. Python servisi, kendi span'inin ebeveyni olarak Node.js servisinin span'ini göstermiş. Aynı bağ, satır 6 ile 8 ve satır 11 ile 12 arasında da var.

Bu bölümün en önemli fikri bu: Bir **Client** span'i ile onun karşılığı olan **Server** span'i, iki ayrı süreçte, iki ayrı dilde, belki iki ayrı makinede oluşur. Ama aynı `TraceId`'yi paylaşırlar ve Server span'i Client span'ine ebeveyn olarak bağlanır.

Süreler de hikâyeyi anlatıyor: Web'in Client span'i 6,4 ms, katalog'un Server span'i 5,6 ms. Aradaki 0,8 ms, isteğin ağda geçirdiği ve iki tarafın kendi hazırlık işleri için harcadığı süre. Bu fark büyükse, sorunun servislerde değil aradaki ağda olduğunu düşünmeye başlarsınız.

Arayüzde aynı trace:

![İki servisli trace: web (sarı) ve katalog (mavi) span'leri tek şelalede](gorseller/bolum-07/01-dagitik-trace.png)

ClickStack her servise ayrı bir renk veriyor: `web` sarı, `katalog` mavi. Üst satırda özet: `14 spans, 3 logs, 0 errors`. Sağ panelde seçili olan, katalog'un `POST /kitaplar/<int:kitap_id>/satin-al` span'i. **HTTP Request** bölümünde isteğin adresi, cevap kodu (`200 OK`) ve rotası özetlenmiş. **Copy as cURL** düğmesi bu isteği terminalden tekrarlamanız için hazır bir `curl` komutu kopyalar.

## 7.5 Bağlam nasıl taşınıyor: traceparent

Python servisi, kendisini çağıranın trace kimliğini nereden biliyor? Cevap, HTTP isteğine eklenen bir başlıkta: **`traceparent`**.

Node.js'in `fetch` enstrümantasyonu, katalog'a giden her isteğe şuna benzer bir başlık ekler:

```text
traceparent: 00-51ccd054834ae3781193d1655c222695-2d7ca29a88765e67-01
```

Bu başlık **W3C Trace Context** adlı bir standarda göre yazılır ve tire ile ayrılmış dört parçadan oluşur:

| Parça | Örnek | Anlamı |
|---|---|---|
| Sürüm | `00` | Biçimin sürümü |
| Trace kimliği | `51ccd054834ae3781193d1655c222695` | 32 onaltılık karakter: Bütün yolculuğun kimliği |
| Ebeveyn kimliği | `2d7ca29a88765e67` | 16 onaltılık karakter: İsteği gönderen span'in kimliği |
| Bayraklar | `01` | `01`: Bu trace örneklenmiş, yani kaydediliyor |

Flask enstrümantasyonu gelen istekte bu başlığı arar. Bulursa yeni bir trace başlatmak yerine, oluşturduğu span'i başlıktaki trace'e ekler ve ebeveyn olarak başlıktaki span'i gösterir. İşte bütün sihir bu kadar. İki servisin aynı dilde yazılmış olması, aynı kütüphaneyi kullanması ya da birbirini tanıması gerekmiyor. Standart bir başlık yeterli.

Bunu kendimiz deneyebiliriz. `traceparent-deneme.sh` betiği rastgele bir trace kimliği ve ebeveyn kimliği uydurur ve katalog servisine bu başlıkla bir istek gönderir:

```bash
./traceparent-deneme.sh
```

```text
Gönderilen traceparent: 00-51ccd054834ae3781193d1655c222695-2d7ca29a88765e67-01
Cevap: 200
Birkaç saniye sonra bu trace'i ClickHouse'ta arayın:
  docker exec clickstack clickhouse-client --query "SELECT ServiceName, SpanName, TraceId, ParentSpanId FROM otel_traces WHERE TraceId = '51ccd054834ae3781193d1655c222695' FORMAT Vertical"
```

Betiğin önerdiği sorguyu çalıştıralım:

```text
Row 1:
──────
ServiceName:  katalog
SpanName:     GET /kitaplar/<int:kitap_id>
TraceId:      51ccd054834ae3781193d1655c222695
ParentSpanId: 2d7ca29a88765e67

Row 2:
──────
ServiceName:  katalog
SpanName:     SELECT
TraceId:      51ccd054834ae3781193d1655c222695
ParentSpanId: df0a4f44037a633a
```

Katalog servisi bizim uydurduğumuz trace kimliğini kabul etti ve span'inin ebeveyni olarak bizim uydurduğumuz `2d7ca29a88765e67`'yi gösterdi. `curl` bir span üretmediği için bu ebeveyn ClickStack'te hiçbir zaman görünmeyecek. Arayüzde bu trace'i açarsanız, kök span'i eksik bir trace görürsünüz. Ama prensip açık: Trace bağlamı, bir HTTP başlığından ibaret.

> **Perde arkası:** Bağlamın bir süreçten diğerine taşınmasına **bağlam yayılımı (context propagation)** denir. Gönderen taraf bağlamı başlığa yazar (**inject**), alan taraf başlıktan okur (**extract**). OpenTelemetry SDK'ları varsayılan olarak W3C Trace Context'i ve onun kardeşi **W3C Baggage**'ı kullanır. Baggage, trace bağlamının yanında servisler arasında taşınmasını istediğiniz anahtar-değer çiftleri içindir (örneğin bir kiracı kimliği). Eski sistemlerde B3 (Zipkin) ya da Jaeger biçiminde başlıklar görebilirsiniz. `OTEL_PROPAGATORS` değişkeniyle bunlar da etkinleştirilebilir.

> **Dikkat:** Bağlam yayılımı zincirdeki **her** halkanın katılımını gerektirir. Araya bu başlıkları silen ya da iletmeyen bir bileşen girerse (eski bir ters vekil sunucu, bir mesaj kuyruğu, elle yazılmış bir HTTP istemcisi), trace o noktada kopar ve ikiye bölünür. Trace'lerinizde beklediğiniz servis görünmüyorsa, önce bu başlığın o servise ulaşıp ulaşmadığını kontrol edin.

## 7.6 Service map

Trace'ler servisler arasındaki çağrıları kaydettiği için, ClickStack bu çağrılardan bir harita çıkarabilir. Sol menüden **Service map**'i açın:

![Service map: web servisinden katalog servisine bir bağ](gorseller/bolum-07/02-service-map.png)

Ekranda görünenler:

- **Düğümler** servisleri, **kesikli çizgiler** aralarındaki çağrıları gösterir. `web` → `katalog` bağını, hiçbir yapılandırma yapmadan, yalnızca trace'lerdeki Client-Server ilişkilerinden çıkardı.
- Haritayı yalnızca Kitapçı'nın servisleriyle sınırlamak için üstteki filtre kutusuna `ServiceName:"web" OR ServiceName:"katalog"` yazdık. Filtre olmadan, Bölüm 5'teki Demo Mağaza'nın servisleri de haritada görünür. Tırnakları unutup `ServiceName:katalog` yazsaydık, adında "katalog" geçen `katalog-api` servisi de haritaya girerdi. Bölüm 6'da gördüğümüz "içerir" davranışı burada da geçerli. Arama kutusuna yazarken açılan küçük pencere, sorgunuzun nasıl yorumlandığını söyler: Tırnaksız yazımda `'ServiceName' contains katalog`, tırnaklı yazımda `'ServiceName' is katalog`.
- Sağ üstteki göstergede düğümlerin **Error rate** (hata oranı), **Latency** (gecikme) ya da **Throughput** (iş hacmi) ile renklendirilmesini seçebilirsiniz. Düğümün büyüklüğü iş hacmini gösterir.
- Üstteki **Sampling 10%** sürgüsü, haritanın span'lerin yüzde kaçından çizileceğini belirler. Büyük veri setlerinde haritanın hızlı açılması için varsayılan olarak bir örneklem kullanılır.

PostgreSQL haritada bir düğüm olarak görünmüyor. Veritabanı span'leri (`SELECT`, `UPDATE`) katalog servisine ait Client span'leri. Karşı tarafta onları karşılayan bir Server span'i yok, çünkü PostgreSQL'in kendisi trace üretmiyor.

## 7.7 Log'lar ve yapılandırılmış alanlar

Web servisi log'larını **pino** ile yazıyor. pino, log'ları düz metin yerine JSON olarak üreten, Node.js dünyasında çok yaygın bir kütüphane. Sepet onaylandığında şu satır çalışıyor:

```javascript
log.info({ kitap: kitap.ad, adet, tutar }, 'Sepet onaylandı');
```

pino enstrümantasyonu bu kaydı bir OpenTelemetry log'una dönüştürür: Mesaj `Body`'ye, ilk parametredeki nesnenin alanları **attribute**'lara gider ve o an etkin olan span'in kimlikleri eklenir. Aynı trace'in log'larına bakalım:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT ServiceName, SeverityText, Body, LogAttributes
  FROM otel_logs WHERE TraceId = '$T' ORDER BY Timestamp"
```

```text
   ┌─ServiceName─┬─SeverityText─┬─Body────────────────────────────────────────────────────────┬─LogAttributes──────────────────────────────────────────────────┐
1. │ katalog     │ info         │ Satış yapıldı: Saatleri Ayarlama Enstitüsü (kalan stok: 20) │ {}                                                             │
2. │ katalog     │ info         │ Satış yapıldı: Saatleri Ayarlama Enstitüsü (kalan stok: 19) │ {}                                                             │
3. │ web         │ info         │ Sepet onaylandı                                             │ {'adet':'2','kitap':'Saatleri Ayarlama Enstitüsü','tutar':'580'} │
   └─────────────┴──────────────┴─────────────────────────────────────────────────────────────┴────────────────────────────────────────────────────────────────┘
```

İki servisin log'ları, tek bir sorguda, aynı trace kimliğiyle. Python log'ları bilgiyi mesajın içine gömmüş (`kalan stok: 20`). pino log'u ise mesajı kısa tutmuş ve bilgileri ayrı alanlara koymuş. İkinci yöntem çok daha kullanışlı: `LogAttributes['kitap']` ile filtreleyebilir, `toFloat64OrZero(LogAttributes['tutar'])` ile toplayabilirsiniz. Bilgiyi mesaj metninden ayıklamak için düzenli ifadelerle uğraşmanız gerekmez. Buna **yapılandırılmış loglama (structured logging)** denir ve gözlemlenebilirlikte iyi alışkanlıkların başında gelir.

> **İpucu:** Python'da da aynısını yapabilirsiniz: `log.info("Satış yapıldı", extra={"kitap.ad": ad, "kitap.kalan_stok": kalan})`. OpenTelemetry'nin `logging` entegrasyonu, `extra` sözlüğündeki alanları log attribute'larına dönüştürür.

> **Not:** Web servisinin `Web servisi 3000 portunda dinliyor` log'u da ClickStack'e gider, ama `TraceId`'si boştur. Uygulama başlarken etkin bir istek, dolayısıyla etkin bir span yoktur. Her log bir trace'e bağlı olmak zorunda değil.

## 7.8 ClickStack'in Node.js SDK'sı

ClickStack, Node.js için kendi SDK'sını da sunuyor: `@clickhouse/clickstack-node`. Bu SDK, standart OpenTelemetry SDK'sının ve `auto-instrumentations-node` paketinin üzerine kurulu. Belgelerine göre üç şey ekliyor: `console.log` çıktılarını yakalamak, yakalanmamış istisnaları kaydetmek ve uygulama kapanırken bekleyen telemetriyi göndermek. Python'daki `hyperdx-opentelemetry` paketinin aksine, bu SDK yapılandırma için doğrudan standart `OTEL_*` değişkenlerini kullanıyor.

Bu SDK'yı da denedik (sürüm 1.0.2). Uygulamada değişen yalnızca başlatma satırı oldu:

```bash
node --import @clickhouse/clickstack-node/register app.mjs
```

Sonuçlar:

- **ES modülleri sorunsuz çalıştı.** Express span'leri ve pino log'ları, `otel.mjs` gibi ek bir dosyaya gerek kalmadan geldi. SDK, yükleyici kancasını kendisi kaydediyor.
- `console.log` ile yazdığımız bir satır, `@opentelemetry/instrumentation-console` kapsamıyla bir log olarak geldi. Standart paketlerde `console` çıktıları yakalanmaz.
- `net` enstrümantasyonu varsayılan olarak açıktı. `tcp.connect` span'leri yine üretildi.

Bir uyumluluk ayrıntısına dikkat edin: SDK, `@opentelemetry/api` paketinin **1.10'dan küçük** bir sürümünü istiyor. `auto-instrumentations-node`'un bizim kullandığımız sürümü (0.85.0) ise **1.10 ve üzerini** istiyor. Bu yüzden iki yolu aynı projede karıştıramazsınız. ClickStack SDK'sını kullanacaksanız `auto-instrumentations-node`'u projeden çıkarın (SDK zaten kendi sürümünü getiriyor) ve `@opentelemetry/api` paketini `1.9.x` sürümüne sabitleyin. Bizim denememizde `npm`, bu çatışmayı `ERESOLVE unable to resolve dependency tree` hatasıyla hemen bildirdi.

Hangisini seçmeli? Bu kitapta standart paketlerle devam ediyoruz, çünkü Bölüm 6'daki taşınabilirlik gerekçesi burada da geçerli. Ama ES modülleriyle yazılmış bir uygulamanız varsa ve `console` çıktılarını da toplamak istiyorsanız, ClickStack SDK'sı kurulumu kolaylaştırıyor. İki yol da aynı OTLP verisini üretir. ClickStack açısından fark yoktur.

## Uygulamayı durdurmak

```bash
docker compose down
```

## Özet

- **Dağıtık izleme**, bir isteğin birden fazla servisteki yolculuğunu tek bir trace'te birleştirir. Bir servisin **Client** span'i, çağırdığı servisin **Server** span'inin ebeveyni olur.
- Node.js'te otomatik enstrümantasyon `@opentelemetry/auto-instrumentations-node` ile yapılır. Yapılandırma, Python'daki gibi `OTEL_*` değişkenleriyle.
- **ES modülleriyle** yazılmış uygulamalarda yükleyici kancası (`@opentelemetry/instrumentation/hook.mjs`) kaydedilmezse Express, pino gibi kütüphaneler **sessizce** enstrümante edilmez. Belirtisi: Yalnızca `GET`, `POST` gibi adlara sahip span'ler ve eksik log'lar.
- `OTEL_NODE_RESOURCE_DETECTORS` ile gereksiz bulut algılayıcılarını, `OTEL_NODE_DISABLED_INSTRUMENTATIONS` ile gürültülü enstrümantasyonları kapatın.
- Trace bağlamı servisler arasında **W3C `traceparent`** başlığıyla taşınır: `sürüm-traceid-ebeveynid-bayraklar`. Zincirdeki bir halka bu başlığı iletmezse trace kopar.
- **Service map**, trace'lerdeki çağrılardan servis haritasını kendiliğinden çıkarır.
- **Yapılandırılmış loglama** (pino'nun alanları gibi), bilgileri `LogAttributes`'a koyar ve sorgulamayı kolaylaştırır.
- ClickStack'in Node.js SDK'sı ES modüllerini ve `console` çıktılarını kendiliğinden destekler. `@opentelemetry/api` sürüm gereksinimi standart paketlerle çakışır, ikisini karıştırmayın.

## Kendinizi sınayın

1. Bir trace'te `web` servisinin Client span'i ile `katalog` servisinin Server span'i arasındaki bağı hangi iki alan kurar?
2. Bir Node.js uygulamasında bütün HTTP sunucu span'lerinin adı yalnızca `GET` ve `POST`. Hangi sorundan şüphelenirsiniz?
3. `traceparent: 00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01` başlığındaki trace kimliği ve ebeveyn span kimliği hangileri?
4. Trace'lerinizde web servisinden sonra gelen bir servisin span'leri ayrı bir trace olarak görünüyor. Olası sebepler neler?
5. `log.info("Sipariş alındı: 3 adet, 540 TL")` ile `log.info({ adet: 3, tutar: 540 }, "Sipariş alındı")` arasında, ClickStack'te sorgulama açısından ne fark var?
