# Bölüm 4 — OpenTelemetry'nin Temelleri

Bölüm 3'te bir log gönderdik ama gönderdiğimiz JSON'un yapısını açıklamadan geçtik. Bu bölümde o yapının arkasındaki standarda, yani OpenTelemetry'ye bakacağız. Log, trace ve metrikleri kendi elimizle, tek tek alanlarını yazarak göndereceğiz. Böylece ileride bir SDK bunları sizin yerinize ürettiğinde, perde arkasında ne olduğunu bileceksiniz.

**Bu bölümde:**

- OpenTelemetry'nin ne olduğunu ve hangi parçalardan oluştuğunu,
- Bütün sinyallerin ortak veri modelini: resource, scope ve attribute,
- Anlamsal kuralları (semantic conventions) ve `service.name`'in önemini,
- Log, trace ve metriklerin alanlarını, her birini elle göndererek,
- Bir log'u bir trace'e bağlamayı ve arayüzde log'dan trace'e geçmeyi,
- `telemetrygen` ile sentetik veri üretmeyi öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-04-opentelemetry/`

| Dosya | Ne yapar? |
|---|---|
| `trace-ve-log-gonder.sh` | İki span'li bir trace ve ona bağlı bir log gönderir |
| `metrik-gonder.sh` | Bir gauge ve bir sayaç (sum) metriği gönderir |
| `telemetrygen.sh` | `telemetrygen` ile birkaç servisten sentetik log, trace ve metrik üretir |

Bu bölümdeki bütün betikler, Bölüm 3'te kurduğumuz ClickStack'in çalıştığını ve `CLICKSTACK_API_KEY` değişkeninin ayarlı olduğunu varsayar:

```bash
cd ornekler/bolum-04-opentelemetry
export CLICKSTACK_API_KEY=<Ingestion API key>
```

## 4.1 OpenTelemetry nedir?

Gözlemlenebilirlik araçlarının uzun süre ortak bir dili yoktu. Her üretici kendi ajanını, kendi kütüphanesini ve kendi veri biçimini sunuyordu. Bir araçtan diğerine geçmek, bütün uygulamalardaki izleme kodunu baştan yazmak demekti.

**OpenTelemetry** (kısaca **OTel**) bu sorunu çözmek için ortaya çıktı. 2019'da OpenTracing ve OpenCensus adlı iki projenin birleşmesiyle doğdu ve bugün Cloud Native Computing Foundation (CNCF) çatısı altında geliştiriliyor. OpenTelemetry bir ürün değil, bir **standart ve araç takımıdır**. Telemetri verisinin nasıl üretileceğini, nasıl biçimleneceğini ve nasıl taşınacağını tanımlar. Verinin nerede saklanacağına ve nasıl gösterileceğine karışmaz, o iş ClickStack gibi platformlara kalır.

Pratikteki karşılığı şudur: Uygulamanızı bir kez OpenTelemetry ile enstrümante edersiniz ve veriyi OpenTelemetry'yi destekleyen herhangi bir platforma gönderebilirsiniz. Bugün ClickStack'e, yarın başka bir yere. Uygulama kodunuz değişmez.

OpenTelemetry dört ana parçadan oluşur:

| Parça | Ne yapar? | Nerede çalışır? |
|---|---|---|
| **API ve SDK** | Uygulamanın içinde trace, log ve metrik üretir. Her dil için ayrı SDK vardır (Python, Java, Go, Node.js...). | Uygulamanızın içinde |
| **Collector** | Veriyi alır (receiver), işler (processor) ve bir yere gönderir (exporter). | Ayrı bir süreç ya da container |
| **OTLP** | Bu parçaların birbiriyle konuştuğu protokol. | Ağ üzerinde |
| **Anlamsal kurallar** (semantic conventions) | Alanların adlarını standartlaştırır: HTTP metodunun adı `http.request.method` olur, `method` ya da `httpMethod` değil. | Belgelerde |

Bölüm 3'te SDK kullanmadan, OTLP mesajını elle yazıp doğrudan Collector'a gönderdik. Bu bölümde de aynısını yapacağız. Gerçek hayatta bu mesajları SDK'lar üretir. Ama mesajın yapısını bir kez kendi elinizle yazmak, SDK'nın ne yaptığını anlamanın en kısa yoludur.

### OTLP'nin üç biçimi

OTLP iki taşıma yöntemiyle konuşur ve HTTP'de iki farklı kodlama kabul eder:

| Taşıma | Port | Kodlama | Kim kullanır? |
|---|---|---|---|
| gRPC | 4317 | Protobuf (ikili) | SDK'lar ve Collector'lar; verimli |
| HTTP | 4318 | Protobuf (ikili) | SDK'lar; gRPC'nin zor olduğu ortamlar |
| HTTP | 4318 | JSON | İnsanlar; öğrenme ve hata ayıklama |

Biz bu bölümde okunabilir olduğu için **HTTP + JSON** kullanacağız. HTTP'de üç adres vardır: log'lar için `/v1/logs`, trace'ler için `/v1/traces`, metrikler için `/v1/metrics`.

## 4.2 Ortak veri modeli: Resource, scope, kayıt

Bölüm 3'te gönderdiğimiz log'un iskeletine tekrar bakalım:

```text
resourceLogs              ← "Bu veri KİMDEN geliyor?"
 └─ resource
     └─ attributes: service.name = "ilk-servisim"
 └─ scopeLogs             ← "Uygulamanın HANGİ PARÇASI üretti?"
     └─ scope: name = "elle-gonderim"
     └─ logRecords        ← "NE oldu?" (asıl kayıtlar)
         └─ timeUnixNano, severityText, body ...
```

Üç sinyalin üçü de bu üç katmanlı yapıyı kullanır. Sadece en içteki kayıtların adı değişir:

| Katman | Log | Trace | Metrik |
|---|---|---|---|
| Kimden? | `resourceLogs` | `resourceSpans` | `resourceMetrics` |
| Hangi parça? | `scopeLogs` | `scopeSpans` | `scopeMetrics` |
| Ne oldu? | `logRecords` | `spans` | `metrics` |

**Resource**, veriyi üreten varlığı tanımlar: hangi servis, hangi sürüm, hangi sunucu, hangi ortam. Bir uygulamanın ürettiği bütün log, trace ve metrikler aynı resource bilgisini taşır. Bu bilgi her kayıtta tekrarlanmaz. Bir kez yazılır ve altındaki bütün kayıtlar için geçerli olur.

**Scope** (tam adıyla *instrumentation scope*), uygulamanın içinde veriyi üreten kütüphaneyi ya da modülü belirtir. Örneğin bir Python uygulamasında Flask isteklerinin span'lerini `opentelemetry.instrumentation.flask` scope'u, veritabanı sorgularının span'lerini başka bir scope üretir. Sorun ararken "Bu veriyi kim üretti?" sorusunun cevabı buradadır.

**Kayıtlar**, asıl olaylardır: log satırları, span'ler, metrik ölçümleri.

### Attribute'lar

Her katman **attribute** (öznitelik) taşıyabilir. Attribute bir anahtar ve tipli bir değerden oluşur:

```json
{ "key": "http.response.status_code", "value": { "intValue": "201" } }
```

Değer tipleri `stringValue`, `intValue`, `doubleValue`, `boolValue`, `arrayValue` ve `kvlistValue` olabilir. OTLP/JSON'da 64 bitlik tamsayılar (`intValue`) tırnak içinde metin olarak yazılabilir. Bunun sebebi JavaScript'in çok büyük tamsayıları kayıpsız işleyememesidir.

> **Perde arkası:** ClickStack, attribute'ları ClickHouse'ta `Map(LowCardinality(String), String)` tipinde sütunlarda saklar. Yani değerin tipi ne olursa olsun, tabloya **metin olarak** yazılır. Aşağıdaki örneklerde `intValue: 201` olarak gönderdiğimiz değerin tabloda `'201'`, `doubleValue: 249.90` değerinin de `'249.9'` olarak durduğunu göreceksiniz. Sayısal karşılaştırma yaparken (`> 200` gibi) bunu bilmek gerekir. Bölüm 5'te konuyu SQL tarafından ele alacağız.

## 4.3 Anlamsal kurallar ve `service.name`

Bir HTTP isteğinin metodunu bir ekip `method`, başka bir ekip `http_method`, üçüncüsü `httpVerb` diye kaydederse, bu veriler üzerinde ortak bir dashboard kurmak imkânsızlaşır. **Anlamsal kurallar (semantic conventions)**, yaygın kavramlar için standart alan adları tanımlayarak bu sorunu çözer.

Bu kitapta en sık karşılaşacağınız alanlar şunlar:

| Alan | Katman | Anlamı | Örnek |
|---|---|---|---|
| `service.name` | resource | Servisin adı | `siparis-servisi` |
| `service.version` | resource | Servisin sürümü | `1.4.2` |
| `deployment.environment.name` | resource | Ortam | `uretim`, `test` |
| `http.request.method` | span | HTTP metodu | `POST` |
| `http.route` | span | İsteğin eşleştiği yol şablonu | `/siparisler/{id}` |
| `http.response.status_code` | span | HTTP cevap kodu | `201` |
| `db.system.name` | span | Veritabanı türü | `postgresql` |
| `db.query.text` | span | Çalıştırılan sorgu | `SELECT ...` |

Bu alanların bazıları zaman içinde yeniden adlandırıldı. Eski kaynaklarda `http.method`, `http.status_code` ya da `deployment.environment` görebilirsiniz. Biz güncel adları kullanıyoruz. ClickStack'in tabloları da güncel adlarla çalışır. Örneğin `otel_logs` tablosunda `deployment.environment.name` için hızlı filtreleme amacıyla ayrı bir sütun tutulur.

### `service.name` neden en önemli alan?

Arayüzdeki hemen her ekran servis adına göre çalışır: filtreler, servis haritası, dashboard'lar. `service.name` göndermezseniz ne olur? Deneyelim:

```bash
N="$(date +%s)000000000"
curl -sS -o /dev/null -w "%{http_code}\n" http://localhost:4318/v1/logs \
  -H "Content-Type: application/json" -H "authorization: ${CLICKSTACK_API_KEY}" \
  -d '{"resourceLogs":[{"resource":{"attributes":[]},"scopeLogs":[{"logRecords":[
       {"timeUnixNano":"'$N'","severityText":"INFO","body":{"stringValue":"test: servis adi yok"}}]}]}]}'
```

```text
200
```

Collector kaydı kabul etti. Tabloya bakalım:

```bash
docker exec clickstack clickhouse-client --query "
  SELECT Body, ServiceName FROM otel_logs
  WHERE Body = 'test: servis adi yok'
  FORMAT PrettyCompact"
```

```text
   ┌─Body─────────────────┬─ServiceName─┐
1. │ test: servis adi yok │             │
   └──────────────────────┴─────────────┘
```

Kayıt yerinde ama `ServiceName` boş. Bu log'u servise göre yapılan hiçbir filtrede bulamazsınız. OpenTelemetry SDK'ları `service.name` verilmediğinde genellikle `unknown_service` gibi bir varsayılan değer koyar. Bu da daha iyi sayılmaz. Her uygulamaya mutlaka anlamlı bir servis adı verin.

## 4.4 Log'lar yakından

Bir log kaydının alanları şunlardır:

| Alan | Anlamı |
|---|---|
| `timeUnixNano` | Olayın gerçekleştiği an (Unix zamanı, nanosaniye) |
| `observedTimeUnixNano` | Olayın toplayıcı tarafından görüldüğü an |
| `severityNumber` | Sayısal seviye (1–24) |
| `severityText` | Seviyenin metin hâli (`INFO`, `ERROR`...) |
| `body` | Log mesajı |
| `attributes` | Bu kayda özgü ek bilgiler |
| `traceId`, `spanId` | Log'un yazıldığı anda içinde bulunulan trace ve span |

### Seviyeler

OpenTelemetry seviyeleri 1 ile 24 arasında bir sayıyla tanımlar. Her ana seviyeye dörder sayı ayrılmıştır:

| Aralık | Seviye |
|---|---|
| 1–4 | TRACE |
| 5–8 | DEBUG |
| 9–12 | INFO |
| 13–16 | WARN |
| 17–20 | ERROR |
| 21–24 | FATAL |

`severityNumber` ve `severityText` alanlarından birini ya da ikisini birden gönderebilirsiniz. ClickStack'te ikisinin davranışı farklı. Bunu denedik:

| Gönderilen | `SeverityText` sütunu | `SeverityNumber` sütunu |
|---|---|---|
| `severityText: "INFO"` | `info` | `0` |
| `severityText: "Kritik"` | `kritik` | `0` |
| `severityNumber: 17` (metin yok) | `error` | `17` |
| `severityNumber: 9`, `severityText: "INFO"` | `info` | `9` |

Yani Collector metni her zaman küçük harfe çeviriyor ve yalnızca sayı geldiğinde metni sayıdan türetiyor. Yalnızca metin geldiğinde ise sayıyı türetmiyor. En güvenli yol ikisini birlikte göndermektir. SDK'lar bunu zaten sizin yerinize yapar.

### Zaman damgası

> **Dikkat:** Bir log kaydında `timeUnixNano` ve `observedTimeUnixNano` alanlarının ikisi de yoksa kayıt **hiçbir hata vermeden kaybolur**. Bunu denedik: Collector `200 OK` döndü, ama kayıt tabloda yoktu. ClickHouse'un iç kayıtlarına baktığımızda olanı gördük: Zaman damgası olmayan kayıt `1970-01-01` tarihine yazılmış, tablonun 30 günlük saklama kuralı (TTL) da onu aynı saniye içinde silmişti. Yalnızca `observedTimeUnixNano` verildiğinde ise kayıt o zamanla saklandı. SDK'lar her iki alanı da doldurur. Bu tuzak, bizim gibi OTLP mesajını elle yazanlar içindir.

## 4.5 Trace'ler yakından

Şimdi bir trace gönderelim. Senaryomuz şu: `siparis-servisi` adlı bir servis yeni bir sipariş isteği alıyor. İsteği işlerken stok veritabanına bir sorgu atıyor ve işi bittiğinde bir log yazıyor.

Bir span'in alanları:

| Alan | Anlamı |
|---|---|
| `traceId` | Trace'in kimliği: 16 bayt, yani 32 onaltılık (hex) karakter. Bir trace'in bütün span'lerinde aynıdır. |
| `spanId` | Span'in kimliği: 8 bayt, yani 16 hex karakter. |
| `parentSpanId` | Ebeveyn span'in kimliği. Kök span'de boştur. |
| `name` | Span'in adı. Genellikle işlemin kendisi: `POST /siparisler`, `SELECT stok`. |
| `kind` | Span'in rolü (aşağıdaki tablo). |
| `startTimeUnixNano`, `endTimeUnixNano` | Başlangıç ve bitiş anları. Süre bu ikisinin farkıdır. |
| `attributes` | Ek bilgiler |
| `status` | Sonuç: `0` UNSET (belirtilmemiş), `1` OK, `2` ERROR |

**Span türleri (`kind`):**

| Değer | Tür | Ne zaman? |
|---|---|---|
| 1 | INTERNAL | Uygulama içi bir işlem |
| 2 | SERVER | Dışarıdan gelen bir isteği karşılarken |
| 3 | CLIENT | Dışarıya istek atarken (veritabanı, başka bir servis) |
| 4 | PRODUCER | Bir kuyruğa mesaj bırakırken |
| 5 | CONSUMER | Bir kuyruktan mesaj alırken |

OTLP/JSON'da bu tür sabit listeler (enum) sayıyla yazılır. Arayüz bunları okunabilir adlara çevirir.

### İki span'li bir trace

`trace-ve-log-gonder.sh` betiği önce kimlikleri rastgele üretir ve zamanları hesaplar:

```bash
TRACE_ID="$(openssl rand -hex 16)"   # 32 hex karakter: tüm isteğin kimliği
KOK_SPAN="$(openssl rand -hex 8)"    # 16 hex karakter: kök span'in kimliği
ALT_SPAN="$(openssl rand -hex 8)"    # 16 hex karakter: alt span'in kimliği

T0="$(date +%s)000000000"
ALT_BASLA=$(( T0 +  20000000 ))   # +20 ms
ALT_BITIS=$(( T0 + 140000000 ))   # +140 ms  -> alt span 120 ms sürdü
LOG_ZAMANI=$(( T0 + 150000000 ))  # +150 ms
KOK_BITIS=$(( T0 + 180000000 ))   # +180 ms  -> tüm istek 180 ms sürdü
```

Ardından iki span'i tek bir mesajda gönderir. Mesajın span kısmı şöyle:

```json
"spans": [
  { "traceId": "${TRACE_ID}", "spanId": "${KOK_SPAN}", "parentSpanId": "",
    "name": "POST /siparisler", "kind": 2,
    "startTimeUnixNano": "${T0}", "endTimeUnixNano": "${KOK_BITIS}",
    "attributes": [
      { "key": "http.request.method",       "value": { "stringValue": "POST" } },
      { "key": "http.route",                "value": { "stringValue": "/siparisler" } },
      { "key": "http.response.status_code", "value": { "intValue": "201" } },
      { "key": "musteri.id",                "value": { "stringValue": "M-1001" } }
    ],
    "status": { "code": 1 } },
  { "traceId": "${TRACE_ID}", "spanId": "${ALT_SPAN}", "parentSpanId": "${KOK_SPAN}",
    "name": "SELECT stok", "kind": 3,
    "startTimeUnixNano": "${ALT_BASLA}", "endTimeUnixNano": "${ALT_BITIS}",
    "attributes": [
      { "key": "db.system.name", "value": { "stringValue": "postgresql" } },
      { "key": "db.query.text",  "value": { "stringValue": "SELECT adet FROM stok WHERE urun_id = $1" } }
    ],
    "status": { "code": 0 } }
]
```

Dikkat edilecek noktalar:

- İki span de aynı `traceId`'yi taşıyor. Bu, onları aynı isteğin parçası yapıyor.
- Alt span'in `parentSpanId` alanı kök span'in `spanId`'sini gösteriyor. Şelale görünümündeki iç içe yapı buradan gelir.
- Kök span `kind: 2` (SERVER), çünkü dışarıdan gelen isteği karşılıyor. Alt span `kind: 3` (CLIENT), çünkü veritabanına istek atıyor.
- Kök span'e standart HTTP alanlarının yanında kendi alanımızı da ekledik: `musteri.id`. Bölüm 1'deki "geniş olay" fikri tam olarak budur.

Resource kısmında servisin adı, sürümü ve ortamı var:

```json
"resource": { "attributes": [
  { "key": "service.name",                "value": { "stringValue": "siparis-servisi" } },
  { "key": "service.version",             "value": { "stringValue": "1.4.2" } },
  { "key": "deployment.environment.name", "value": { "stringValue": "gelistirme" } }
] }
```

### Trace'e bağlı bir log

Betik, trace'i gönderdikten sonra aynı resource ile bir log gönderir. Bu log'u diğerlerinden ayıran şey son iki alanıdır:

```json
"logRecords": [{
  "timeUnixNano": "${LOG_ZAMANI}",
  "severityNumber": 9, "severityText": "INFO",
  "body": { "stringValue": "Sipariş oluşturuldu: S-5001" },
  "traceId": "${TRACE_ID}", "spanId": "${KOK_SPAN}",
  "attributes": [
    { "key": "siparis.id",    "value": { "stringValue": "S-5001" } },
    { "key": "siparis.tutar", "value": { "doubleValue": 249.90 } }
  ] }]
```

`traceId` ve `spanId`, bu log'un kök span'in çalıştığı sırada yazıldığını söylüyor. Bölüm 1'de konuştuğumuz ilişkilendirme (correlation) bu iki alanla kurulur. Gerçek bir uygulamada SDK bu alanları kendiliğinden doldurur.

Betiği çalıştıralım:

```bash
./trace-ve-log-gonder.sh
```

```text
  /v1/traces -> HTTP 200
  /v1/logs -> HTTP 200
Trace ID: 022f0ac5d29210e83c8e0e0c0d38f06d
```

Trace kimliği her çalıştırmada rastgele üretildiği için sizinki farklı olacak.

### Arayüzde: Log'dan trace'e

Arayüzde **Search** ekranında, kaynak **Logs** iken şunu arayın:

```text
"Sipariş oluşturuldu"
```

Çıkan kayda tıklayın:

![Trace'e bağlı log: View Trace düğmesi ve Trace Logs, Service Map sekmeleri](gorseller/bolum-04/01-tracee-bagli-log.png)

Bölüm 3'teki log ayrıntısıyla karşılaştırın. Bu kez birkaç yeni şey var:

- Üst satırda **Trace ID** bağlantısı ve sağda **View Trace** düğmesi,
- Yeni sekmeler: **Trace Logs** (bu trace'e ait bütün log'lar) ve **Service Map** (bu trace'in geçtiği servisler),
- **Log Attributes** altında `siparis.id` ve `siparis.tutar`,
- **Resource Attributes** altında servis adı, sürümü ve ortam.

Bunların hepsi log'a `traceId` eklediğimiz için geldi. **View Trace**'e tıklayın:

![Trace şelale görünümü: POST /siparisler 180 ms, SELECT stok 120 ms, log işareti](gorseller/bolum-04/02-trace-selale.png)

Gönderdiğimiz yapı tam olarak burada:

- `POST /siparisler` 180 ms sürmüş ve en dışta duruyor.
- `SELECT stok` 20. milisaniyede başlamış, 120 ms sürmüş ve kök span'in içinde duruyor.
- Yeşil küçük işaret, 150. milisaniyede yazdığımız log.
- Üstte bir özet: **2 spans, 1 log, 0 errors · Total duration: 180ms**.
- Sağ panelde, kök span'in **HTTP Request** bölümü `POST`, `201 Created` ve `/siparisler` bilgilerini gösteriyor. Arayüz bunları anlamsal kurallara uygun adlandırdığımız attribute'lardan okudu.

Alan adlarını standartlara uygun seçmenin karşılığını burada görüyorsunuz. `http.response.status_code` yerine `durum` deseydik, arayüz bu bilgiyi böyle gösteremezdi.

### Perde arkası: `otel_traces` tablosu

Aynı trace'i ClickHouse'tan okuyalım (trace kimliğini kendinizinkiyle değiştirin):

```bash
docker exec clickstack clickhouse-client --query "
  SELECT SpanName, SpanKind, ParentSpanId, Duration/1e6 AS sure_ms, StatusCode, SpanAttributes
  FROM otel_traces
  WHERE TraceId = '022f0ac5d29210e83c8e0e0c0d38f06d'
  FORMAT PrettyCompact"
```

```text
   ┌─SpanName─────────┬─SpanKind─┬─ParentSpanId─────┬─sure_ms─┬─StatusCode─┬─SpanAttributes────────────────────────────────────────────────────────────────────────────────────────────────────┐
1. │ POST /siparisler │ Server   │                  │     180 │ Ok         │ {'http.request.method':'POST','http.response.status_code':'201','http.route':'/siparisler','musteri.id':'M-1001'} │
2. │ SELECT stok      │ Client   │ e8ed2aea5cb42a8c │     120 │ Unset      │ {'db.query.text':'SELECT adet FROM stok WHERE urun_id = $1','db.system.name':'postgresql'}                        │
   └──────────────────┴──────────┴──────────────────┴─────────┴────────────┴───────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

Gözlemler:

- `kind: 2` → `Server`, `kind: 3` → `Client`, `status.code: 1` → `Ok`, `status.code: 0` → `Unset` olarak çevrilmiş.
- `Duration` sütunu nanosaniye cinsinden tutuluyor. Milisaniyeye çevirmek için `1e6`'ya böldük.
- `http.response.status_code` değerini sayı olarak gönderdik, ama `SpanAttributes` içinde `'201'` metni olarak duruyor.

Log tarafında da aynı trace kimliğini görebilirsiniz:

```bash
docker exec clickstack clickhouse-client --query "
  SELECT Timestamp, SeverityText, SeverityNumber, Body, TraceId, SpanId, LogAttributes
  FROM otel_logs
  WHERE TraceId = '022f0ac5d29210e83c8e0e0c0d38f06d'
  FORMAT PrettyCompact"
```

```text
   ┌─────────────────────Timestamp─┬─SeverityText─┬─SeverityNumber─┬─Body────────────────────────┬─TraceId──────────────────────────┬─SpanId───────────┬─LogAttributes───────────────────────────────────┐
1. │ 2026-12-20 22:35:21.150000000 │ info         │              9 │ Sipariş oluşturuldu: S-5001 │ 022f0ac5d29210e83c8e0e0c0d38f06d │ e8ed2aea5cb42a8c │ {'siparis.id':'S-5001','siparis.tutar':'249.9'} │
   └───────────────────────────────┴──────────────┴────────────────┴─────────────────────────────┴──────────────────────────────────┴──────────────────┴─────────────────────────────────────────────────┘
```

Log'un `SpanId` değeri, trace tablosundaki alt span'in `ParentSpanId` değeriyle, yani kök span'le aynı. Arayüzün log ile trace arasında kurduğu bağın arkasında bu iki tablo arasındaki basit bir eşleşme var.

## 4.6 Metrikler yakından

Metriklerin yapısı log ve trace'lerden biraz farklıdır. Bir metriğin adı, birimi ve açıklaması vardır. Ölçümler ise **veri noktası (data point)** olarak gönderilir. Her veri noktası bir zaman, bir değer ve isteğe bağlı attribute'lar taşır.

Bölüm 1'de üç temel metrik türünden söz etmiştik. `metrik-gonder.sh` bunlardan ikisini gönderir:

```json
"metrics": [
  { "name": "kuyruk.uzunlugu", "unit": "{is}", "description": "Bekleyen iş sayısı",
    "gauge": { "dataPoints": [
      { "asInt": "${KUYRUK}", "timeUnixNano": "${SIMDI}",
        "attributes": [ { "key": "kuyruk.adi", "value": { "stringValue": "odeme" } } ] } ] } },
  { "name": "siparis.sayisi", "unit": "{siparis}", "description": "Oluşturulan toplam sipariş",
    "sum": { "aggregationTemporality": 2, "isMonotonic": true, "dataPoints": [
      { "asInt": "${TOPLAM}", "startTimeUnixNano": "${BASLANGIC}", "timeUnixNano": "${SIMDI}" } ] } }
]
```

- **`kuyruk.uzunlugu`** bir **gauge**. Her ölçümde o anki değeri bildirir. Değer artabilir de azalabilir de.
- **`siparis.sayisi`** bir **sum** (sayaç). İki alanı önemli:
  - `isMonotonic: true`: Bu değer yalnızca artar.
  - `aggregationTemporality: 2` (**CUMULATIVE**, kümülatif): Her ölçüm, `startTimeUnixNano`'dan bu yana biriken **toplamı** bildirir. Diğer seçenek `1` (**DELTA**), yani yalnızca son ölçümden bu yana olan artış.
- Birimler süslü parantezle yazılmış: `{is}`, `{siparis}`. OpenTelemetry'de saniye için `s`, bayt için `By` gibi standart birimler kullanılır. Standart bir birimi olmayan sayımlar ise süslü parantez içinde açıklanır.

Betik beş saniye arayla ölçüm gönderir. Kuyruk uzunluğu her seferinde rastgele seçilir, sayaç da her adımda 0 ile 9 arasında artar. Üç ölçüm gönderelim:

```bash
./metrik-gonder.sh 3
```

```text
  #1 kuyruk=4 toplam_siparis=8 -> HTTP 200
  #2 kuyruk=35 toplam_siparis=16 -> HTTP 200
  #3 kuyruk=1 toplam_siparis=23 -> HTTP 200
```

Şimdi uygulamamız yeniden başlatılmış gibi düşünelim ve betiği bir kez daha çalıştıralım:

```bash
./metrik-gonder.sh 2
```

```text
  #1 kuyruk=5 toplam_siparis=0 -> HTTP 200
  #2 kuyruk=14 toplam_siparis=3 -> HTTP 200
```

Değerler rastgele üretildiği için sizdeki sayılar farklı olacak.

### Perde arkası: Her metrik türünün ayrı bir tablosu var

Log'lar ve trace'ler birer tabloda dururken, metrikler türlerine göre ayrı tablolara yazılır: `otel_metrics_gauge`, `otel_metrics_sum`, `otel_metrics_histogram` ve diğerleri. Çünkü her türün saklaması gereken alanlar farklıdır. Gauge tablosuna bakalım:

```bash
docker exec clickstack clickhouse-client --query "
  SELECT MetricName, MetricUnit, TimeUnix, Value, Attributes
  FROM otel_metrics_gauge WHERE MetricName = 'kuyruk.uzunlugu' ORDER BY TimeUnix
  FORMAT PrettyCompact"
```

```text
   ┌─MetricName──────┬─MetricUnit─┬────────────TimeUnix─┬─Value─┬─Attributes─────────────┐
1. │ kuyruk.uzunlugu │ {is}       │ 2026-12-20 22:35:26 │     4 │ {'kuyruk.adi':'odeme'} │
2. │ kuyruk.uzunlugu │ {is}       │ 2026-12-20 22:35:31 │    35 │ {'kuyruk.adi':'odeme'} │
3. │ kuyruk.uzunlugu │ {is}       │ 2026-12-20 22:35:36 │     1 │ {'kuyruk.adi':'odeme'} │
4. │ kuyruk.uzunlugu │ {is}       │ 2026-12-20 22:35:36 │     5 │ {'kuyruk.adi':'odeme'} │
5. │ kuyruk.uzunlugu │ {is}       │ 2026-12-20 22:35:41 │    14 │ {'kuyruk.adi':'odeme'} │
   └─────────────────┴────────────┴─────────────────────┴───────┴────────────────────────┘
```

İki çalıştırmanın beş ölçümü de burada. Gauge değeri inip çıkıyor, bu beklenen bir durum. İkinci çalıştırmayı birincinin hemen ardından başlattığımız için 3. ve 4. satırların zamanı aynı saniyeye düştü.

Sayaç tablosunda ise gauge'da olmayan iki sütun var: `IsMonotonic` ve `AggregationTemporality`.

```bash
docker exec clickstack clickhouse-client --query "
  SELECT MetricName, TimeUnix, Value, IsMonotonic, AggregationTemporality
  FROM otel_metrics_sum WHERE MetricName = 'siparis.sayisi' ORDER BY TimeUnix
  FORMAT PrettyCompact"
```

```text
   ┌─MetricName─────┬────────────TimeUnix─┬─Value─┬─IsMonotonic─┬─AggregationTemporality─┐
1. │ siparis.sayisi │ 2026-12-20 22:35:26 │     8 │ true        │                      2 │
2. │ siparis.sayisi │ 2026-12-20 22:35:31 │    16 │ true        │                      2 │
3. │ siparis.sayisi │ 2026-12-20 22:35:36 │    23 │ true        │                      2 │
4. │ siparis.sayisi │ 2026-12-20 22:35:36 │     0 │ true        │                      2 │
5. │ siparis.sayisi │ 2026-12-20 22:35:41 │     3 │ true        │                      2 │
   └────────────────┴─────────────────────┴───────┴─────────────┴────────────────────────┘
```

### Sayaç sıfırlanınca

Sayaç tablosunun dördüncü satırına bakın: Değer 23'ten 0'a düşmüş. Monoton, yani "yalnızca artan" bir değer nasıl azaldı? Betiği ikinci kez çalıştırdığımızda, tıpkı yeniden başlatılan bir uygulama gibi sayaç sıfırdan saymaya başladı ve yeni bir `startTimeUnixNano` ile gönderildi. Buna **sayaç sıfırlanması (counter reset)** denir ve gerçek uygulamalarda her yeniden başlatmada yaşanır.

Kümülatif bir sayaçtan "dakikada kaç sipariş geldi?" gibi bir oran hesaplarken ardışık değerlerin farkı alınır ve sıfırlanmalar ayrıca ele alınır. ClickStack'in grafik oluşturucusu bunu sizin yerinize yapar. Bölüm 12'de bu metrikleri grafiğe dökeceğiz.

## 4.7 Sentetik veri üretmek: telemetrygen

Elle mesaj yazmak öğreticidir ama yavaştır. Arayüzü keşfetmek için daha fazla veriye ihtiyacımız var. **telemetrygen**, OpenTelemetry Collector projesinin bir parçası olan küçük bir araçtır ve istediğiniz hızda sentetik log, trace ve metrik üretir.

`telemetrygen.sh` betiği, telemetrygen'i Docker imajı olarak çalıştırır. Kurmanız gereken bir şey yok. Betiğin kalbi şu fonksiyondur:

```bash
IMAJ="ghcr.io/open-telemetry/opentelemetry-collector-contrib/telemetrygen:v0.165.0"

docker run --rm --network container:clickstack "$IMAJ" "$sinyal" \
  --otlp-endpoint localhost:4317 --otlp-insecure \
  --otlp-header "authorization=\"${CLICKSTACK_API_KEY}\"" \
  --rate 5 --duration 20s "$@"
```

Buradaki ilginç parametre `--network container:clickstack`. Bölüm 3'te portları `127.0.0.1`'e bağlamıştık. Başka bir container'ın içinden bakıldığında bu adres o container'ın kendisini gösterir, bizim bilgisayarımızı değil. Bu parametre telemetrygen container'ını, ClickStack container'ının ağını paylaşacak şekilde başlatır. Böylece telemetrygen için `localhost:4317`, doğrudan ClickStack'in Collector'ı olur. Container ağ modu Docker'ın standart bir özelliğidir. Biz Linux'ta test ettik.

Diğer parametreler:

| Parametre | Anlamı |
|---|---|
| `--otlp-endpoint localhost:4317` | gRPC adresi. telemetrygen varsayılan olarak gRPC kullanır. |
| `--otlp-insecure` | TLS olmadan bağlan (yerel test için). |
| `--otlp-header 'authorization="..."'` | API anahtarı. Değer çift tırnak içinde verilmelidir. |
| `--rate 5 --duration 20s` | Saniyede 5 kayıt, 20 saniye boyunca. |

Betik üç servisten (`vitrin`, `sepet`, `odeme`) log, iki servisten trace ve metrik üretir. `odeme` servisinin trace'leri bilerek hatalı (`--status-code Error`) ve yavaş (`--span-duration 450ms`) üretiliyor. İlerideki bölümlerde bu "sorunlu servisi" arayüzde bulacağız.

```bash
./telemetrygen.sh
```

```text
Loglar gönderiliyor (her komut ~20 sn)...
  ✓ logs --service vitrin --severity-text Info --severity-number 9 --body GET /urunler 200
  ✓ logs --service sepet --severity-text Warn --severity-number 13 --body ödeme onayı yeniden deneniyor
  ✓ logs --service odeme --severity-text Error --severity-number 17 --body ödeme sağlayıcısı zaman aşımı
Trace'ler gönderiliyor...
  ✓ traces --service vitrin --child-spans 3 --span-duration 80ms --status-code Ok
  ✓ traces --service odeme --child-spans 3 --span-duration 450ms --status-code Error
Metrikler gönderiliyor...
  ✓ metrics --service vitrin --metric-type Sum --otlp-metric-name http.server.requests --aggregation-temporality cumulative
  ✓ metrics --service odeme --metric-type Histogram --otlp-metric-name http.server.duration
Bitti. Arayüzde son 15 dakikayı inceleyin.
```

Betik yaklaşık iki buçuk dakika sürer. Bittiğinde ne geldiğini sayalım:

```bash
docker exec clickstack clickhouse-client --query "
  SELECT ServiceName, SeverityText, count() FROM otel_logs
  WHERE ServiceName IN ('vitrin','sepet','odeme') GROUP BY ALL ORDER BY 1
  FORMAT PrettyCompact"
```

```text
   ┌─ServiceName─┬─SeverityText─┬─count()─┐
1. │ odeme       │ error        │     102 │
2. │ sepet       │ warn         │     102 │
3. │ vitrin      │ info         │     102 │
   └─────────────┴──────────────┴─────────┘
```

Saniyede 5 kayıt × 20 saniye ≈ 100 kayıt. Tam olarak 100 değil, çünkü telemetrygen'in zamanlaması kesin değil. Sizde bu sayılar birkaç adet farklı çıkabilir.

```bash
docker exec clickstack clickhouse-client --query "
  SELECT ServiceName, StatusCode, count() AS span, uniqExact(TraceId) AS trace FROM otel_traces
  WHERE ServiceName IN ('vitrin','odeme') GROUP BY ALL
  FORMAT PrettyCompact"
```

```text
   ┌─ServiceName─┬─StatusCode─┬─span─┬─trace─┐
1. │ vitrin      │ Ok         │  104 │    26 │
2. │ odeme       │ Error      │  104 │    26 │
   └─────────────┴────────────┴──────┴───────┘
```

Her servisten 26 trace gelmiş ve her trace 4 span'den oluşuyor: 1 kök span ve `--child-spans 3` ile istediğimiz 3 alt span.

### Arayüzde: Traces kaynağı

Arama ekranında sol üstteki kaynak seçiciden **Traces**'i seçin ve şunu arayın:

```text
ServiceName:odeme OR ServiceName:vitrin
```

![Traces kaynağı: Throughput, Errors ve Duration grafikleri ile span listesi](gorseller/bolum-04/03-traces-kaynagi.png)

Kaynak Traces olduğunda arama ekranı biraz değişir. Listenin üstünde üç grafik belirir: **Throughput** (iş hacmi), **Errors** (hata oranı) ve **Duration** (süre: P99, P95 ve ortalama). Bu üçlüye **RED** (Rate, Errors, Duration) yöntemi denir ve bir servisin sağlığını özetlemenin yaygın bir yoludur. Sol paneldeki **Analysis Mode** altında da trace'lere özgü **Event Deltas** seçeneği çıkar. Bunları Bölüm 11'de inceleyeceğiz.

Şimdilik listedeki kırmızı **Error** satırlarına ve süre sütununa bakın. `odeme` servisinin alt span'leri 450 ms, kök span'leri ise 1350 ms sürüyor. Üç alt span arka arkaya çalıştığı için 3 × 450 = 1350.

## Özet

- **OpenTelemetry**, telemetri verisini üretmek, biçimlendirmek ve taşımak için bir standart ve araç takımıdır. Parçaları: SDK, Collector, OTLP ve anlamsal kurallar.
- OTLP iki yolla taşınır: **gRPC (4317)** ve **HTTP (4318)**. HTTP'de JSON kodlaması öğrenmek ve hata ayıklamak için idealdir.
- Bütün sinyaller aynı yapıyı paylaşır: **resource** (kimden), **scope** (hangi parça), **kayıtlar** (ne oldu).
- **`service.name`** en önemli alandır. Gönderilmezse kayıt servis filtrelerinde görünmez.
- Collector seviye metnini küçük harfe çevirir ve yalnızca sayı geldiğinde metni sayıdan türetir. **Zaman damgası olmayan kayıt sessizce kaybolur.**
- Span'ler `traceId` ile birleşir, `parentSpanId` ile iç içe geçer. Log'a `traceId` ve `spanId` eklemek, arayüzde log'dan trace'e geçişi mümkün kılar.
- Metrikler türlerine göre ayrı tablolarda durur. Kümülatif sayaçlar yeniden başlatmalarda **sıfırlanır**.
- ClickStack attribute değerlerini tipleri ne olursa olsun **metin** olarak saklar.
- `telemetrygen`, ClickStack container'ının ağını paylaşarak (`--network container:clickstack`) sentetik veri üretebilir.

## Kendinizi sınayın

1. Resource attribute'ları ile kayıt attribute'ları arasındaki fark nedir? `service.version` hangisine, `siparis.id` hangisine yazılmalı?
2. Bir span'in `kind` değeri neden SERVER ya da CLIENT olur? Bir veritabanı sorgusunun span'i hangi türdedir?
3. Bir log'a hangi iki alanı eklemek, onu bir trace'e bağlar?
4. Kümülatif bir sayacın değeri 23'ten 0'a düştü. Bu ne anlama gelir?
5. Elle yazdığınız bir OTLP log mesajı `200 OK` aldı ama tabloda hiç görünmüyor. Neyi kontrol edersiniz?
