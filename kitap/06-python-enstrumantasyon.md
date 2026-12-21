# Bölüm 6 — Bir Python Uygulamasını Enstrümante Etmek

Şimdiye kadar telemetriyi ya elle yazdık ya da bir araca ürettirdik. Gerçek hayatta ise telemetri, uygulamanızın kendisinden gelir. Bir kullanıcı bir sayfayı açtığında, uygulamanız o isteğin trace'ini, yazdığı log'ları ve güncellediği metrikleri kendiliğinden gönderir. Bir uygulamaya bu yeteneği kazandırmaya **enstrümantasyon (instrumentation)** denir.

Bu bölümde küçük ama gerçek bir Python uygulamasını, bir veritabanıyla birlikte çalıştıracağız ve OpenTelemetry ile enstrümante edeceğiz. İlk adımda uygulamanın koduna tek satır eklemeyeceğiz. İkinci adımda ise yalnızca bizim bilebileceğimiz iş bilgilerini elle ekleyeceğiz.

**Bu bölümde:**

- Otomatik ve elle enstrümantasyon arasındaki farkı,
- Bir Flask uygulamasını kodunu değiştirmeden enstrümante etmeyi,
- OpenTelemetry SDK'sını ortam değişkenleriyle yapılandırmayı,
- Python log'larını trace'lere bağlı olarak ClickStack'e göndermeyi,
- Anlamsal kurallardaki geçiş dönemini ve bunu nasıl yöneteceğinizi,
- Kendi span'lerinizi, olaylarınızı ve metriklerinizi eklemeyi,
- Telemetri gelmediğinde sorunu nasıl bulacağınızı öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-06-python/`

| Dosya | Ne yapar? |
|---|---|
| `docker-compose.yml` | Katalog servisini ve PostgreSQL veritabanını başlatır |
| `veritabani.sql` | Veritabanını beş kitapla doldurur |
| `katalog/app.py` | Flask uygulaması. İçinde OpenTelemetry kodu yok |
| `katalog/ozel.py` | Elle eklenen span, olay ve metrik |
| `katalog/Dockerfile` | Uygulamayı OpenTelemetry ile birlikte paketler |
| `katalog/requirements.txt` | Sabitlenmiş paket sürümleri |
| `trafik.sh` | Uygulamaya karışık istekler gönderir |

## 6.1 Otomatik ve elle enstrümantasyon

Bir uygulamayı enstrümante etmenin iki yolu var ve ikisi birbirini tamamlar.

**Otomatik enstrümantasyon (zero-code)**, uygulamanızın kullandığı kütüphanelere dışarıdan kanca takar. Web çatınız (Flask, Express, Spring) bir istek aldığında, veritabanı sürücünüz bir sorgu çalıştırdığında, HTTP istemciniz başka bir servisi çağırdığında bunları kendiliğinden span'e dönüştürür. Kodunuza dokunmazsınız.

Bir benzetme: Yeni bir binaya taşındınız ve her kapıya, asansöre, merdivene sayaç takıldı. Kimin hangi kata ne zaman çıktığını artık biliyorsunuz. Ama insanların o katta **ne yaptığını**, toplantının neden uzadığını bilmiyorsunuz. Bunu ancak içerideki biri not alarak söyleyebilir.

**Elle enstrümantasyon (manual)** o not alma işidir. Yalnızca sizin bilebileceğiniz şeyleri kodunuza siz eklersiniz: "stok düşürme" gibi bir iş adımının span'i, sipariş tutarı gibi bir attribute, "satılan kitap sayısı" gibi bir metrik.

Pratikte iyi bir yol şudur: **Önce otomatik enstrümantasyonla başlayın**, gördüklerinize bakın, sonra eksik kalan iş bilgilerini elle ekleyin.

## 6.2 Örnek uygulama: Kitapçı

Bu bölümde ve sonraki bölümlerde **Kitapçı** adını verdiğimiz küçük bir uygulama kullanacağız. Bölüm 5'teki Demo Mağaza bir veri üreteciydi. Kitapçı ise gerçekten çalışan, gerçek bir veritabanına bağlanan bir uygulama.

Kitapçı'nın ilk servisi **katalog**. Python ile, Flask çatısı kullanılarak yazıldı. Kitapları PostgreSQL veritabanında saklıyor. Uç noktaları şunlar:

| Uç nokta | Ne yapar? |
|---|---|
| `GET /kitaplar` | Bütün kitapları listeler |
| `GET /kitaplar/<id>` | Tek bir kitabı getirir. Olmayan bir kitap için 404 döner |
| `POST /kitaplar/<id>/satin-al` | Stoktan bir kitap düşer. Stok bittiyse 409 döner |
| `GET /yavas` | Ağır bir rapor sorgusunu taklit eder (0,5–1,5 saniye) |
| `GET /hata` | Her zaman hata verir |

`app.py` dosyası sıradan bir Flask uygulaması. İçinde OpenTelemetry'ye dair tek bir satır yok. Kitap listesini döndüren fonksiyon şöyle:

```python
@app.get("/kitaplar")
def kitaplar():
    satirlar = sorgu("SELECT id, ad, yazar, fiyat FROM kitaplar ORDER BY id")
    log.info("Kitap listesi istendi, %d kitap döndü", len(satirlar))
    return jsonify([{"id": i, "ad": a, "yazar": y, "fiyat": float(f)} for i, a, y, f in satirlar])
```

Bir veritabanı sorgusu, bir log satırı ve bir JSON cevabı. Birazdan bu üç satırın her birinin ClickStack'te nasıl göründüğüne bakacağız.

## 6.3 Otomatik enstrümantasyon: Paketler

OpenTelemetry'nin Python için otomatik enstrümantasyonu üç parçadan oluşur:

1. **`opentelemetry-distro`**: SDK'yı ve `opentelemetry-instrument` ile `opentelemetry-bootstrap` komutlarını getirir.
2. **`opentelemetry-exporter-otlp`**: Telemetriyi OTLP ile göndermeye yarayan exporter'lar.
3. **Kütüphaneye özel enstrümantasyon paketleri**: Flask için `opentelemetry-instrumentation-flask`, psycopg için `opentelemetry-instrumentation-psycopg` gibi. Her popüler kütüphanenin kendi paketi vardır.

Üçüncü gruptaki paketleri tek tek bulmanız gerekmez. `opentelemetry-bootstrap -a install` komutu, ortamda yüklü kütüphanelere bakar ve uygun enstrümantasyon paketlerini kurar.

`requirements.txt` dosyamız, bütün sürümleri sabitlenmiş hâlde:

```text
flask==3.1.3
gunicorn==27.0.1
psycopg[binary]==3.3.10
opentelemetry-distro==0.67b2
opentelemetry-exporter-otlp==1.46.2
```

`Dockerfile` ise şöyle:

```dockerfile
FROM python:3.12-slim
WORKDIR /uygulama

COPY requirements.txt .
# 1) Uygulamanın kendi paketleri ve OpenTelemetry'nin temel paketleri
RUN pip install --no-cache-dir -r requirements.txt
# 2) Yüklü kütüphaneler için (Flask, psycopg, ...) otomatik enstrümantasyon paketleri
RUN opentelemetry-bootstrap -a install

COPY . .
EXPOSE 5000
# opentelemetry-instrument, uygulamayı OpenTelemetry etkinleştirilmiş olarak başlatır
CMD ["opentelemetry-instrument", "gunicorn", "--workers", "2", "--bind", "0.0.0.0:5000", "app:app"]
```

Son satır işin sırrı. Uygulamayı normalde `gunicorn ... app:app` ile başlatırdık. Başına `opentelemetry-instrument` eklediğimizde, Python uygulama kodunu yüklemeden önce OpenTelemetry SDK'sını kurar ve yüklü bütün enstrümantasyon paketlerini etkinleştirir.

Bizim imajımızda `opentelemetry-bootstrap` şu enstrümantasyon paketlerini kurdu:

```text
asyncio  click  dbapi  exceptions  flask  grpc  jinja2  logging  psycopg
requests  sqlite3  threading  urllib  urllib3  wsgi
```

Listede `flask` ve `psycopg` var, beklediğimiz gibi. `logging` paketi Python log'larını OpenTelemetry'ye aktaracak. Diğerleri, bu kütüphaneler ortamda yüklü olduğu için (çoğu Flask'ın ya da OpenTelemetry'nin kendi bağımlılıkları) kuruldu.

> **Not:** Uygulamayı **Gunicorn** ile çalıştırıyoruz, Flask'ın geliştirme sunucusuyla değil. Flask'ın kendi sunucusu, başlarken "Bu bir geliştirme sunucusudur, üretimde kullanmayın" uyarısı verir. ClickStack belgeleri, Gunicorn gibi önceden çatallanan (pre-fork) sunucularda OpenTelemetry'nin her worker süreci için yeniden yapılandırılması gerekebileceğini söyler. Biz bu bölümdeki sürümlerle (SDK 1.46.2) iki worker'lı Gunicorn'u denedik: Trace'ler, log'lar ve metrikler ek bir ayar yapmadan geldi. Her worker kendi `service.instance.id` değeriyle, ayrı bir kaynak olarak göründü.

## 6.4 Yapılandırma: Ortam değişkenleri

OpenTelemetry SDK'ları kodla da yapılandırılabilir, ama en yaygın ve taşınabilir yol **ortam değişkenleridir**. Bu değişkenlerin adları bütün dillerde aynıdır. Bölüm 7'de Node.js uygulamamızda da aynı değişkenleri kullanacağız.

`docker-compose.yml` dosyasındaki katalog servisinin ayarları:

```yaml
  katalog:
    build: ./katalog
    depends_on:
      postgres:
        condition: service_healthy
    ports:
      - "127.0.0.1:5000:5000"
    environment:
      OTEL_SERVICE_NAME: katalog
      OTEL_RESOURCE_ATTRIBUTES: service.version=1.0.0,deployment.environment.name=gelistirme
      OTEL_EXPORTER_OTLP_ENDPOINT: http://clickstack:4318
      OTEL_EXPORTER_OTLP_PROTOCOL: http/protobuf
      OTEL_EXPORTER_OTLP_HEADERS: authorization=${CLICKSTACK_API_KEY:?CLICKSTACK_API_KEY ayarlı değil}
      OTEL_METRIC_EXPORT_INTERVAL: "10000"
      OTEL_SEMCONV_STABILITY_OPT_IN: http,database
```

| Değişken | Anlamı |
|---|---|
| `OTEL_SERVICE_NAME` | `service.name` resource attribute'u. Bölüm 4'ten hatırlayın: En önemli alan. |
| `OTEL_RESOURCE_ATTRIBUTES` | Diğer resource attribute'ları, `anahtar=değer` çiftleri hâlinde, virgülle ayrılmış. |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | Collector'ın adresi. SDK, sonuna sinyale göre `/v1/traces`, `/v1/logs`, `/v1/metrics` ekler. |
| `OTEL_EXPORTER_OTLP_PROTOCOL` | `http/protobuf` ya da `grpc`. Adres 4318 ise HTTP, 4317 ise gRPC olmalı. |
| `OTEL_EXPORTER_OTLP_HEADERS` | Her isteğe eklenecek başlıklar. ClickStack'in API anahtarı buraya, `authorization=` ile. |
| `OTEL_METRIC_EXPORT_INTERVAL` | Metriklerin kaç milisaniyede bir gönderileceği. Varsayılan 60 saniye. Denemelerde beklememek için 10 saniyeye indirdik. |
| `OTEL_SEMCONV_STABILITY_OPT_IN` | Güncel anlamsal kuralları kullan. 6.6'da açıklayacağız. |

Adrese dikkat: `http://clickstack:4318`. `localhost` değil. Katalog servisi kendi container'ında çalışıyor ve onun için `localhost`, kendisi demek. ClickStack'e Bölüm 3'te oluşturduğumuz `clickstack-ag` ağı üzerinden, container adıyla ulaşıyoruz. Dosyanın sonundaki bölüm, bu projedeki bütün servisleri o ağa bağlar:

```yaml
networks:
  default:
    name: clickstack-ag
    external: true
```

`external: true`, "bu ağı ben oluşturmadım, zaten var, onu kullan" demektir. ClickStack çalışmıyorsa ve ağ yoksa `docker compose up` hata verir.

> **Dikkat:** Python'da `OTEL_EXPORTER_OTLP_PROTOCOL` belirtilmezse SDK **gRPC** kullanır. gRPC isteğini HTTP portuna (4318) gönderirseniz şuna benzer kafa karıştırıcı bir hata alırsınız: `Failed parsing HTTP/2 ... (Trying to connect an http1.x server (HTTP status 401))`. Mesajdaki 401'e aldanmayın: Anahtarınız doğru olabilir, sorun protokoldedir. Biz bu hatayı protokol ayarını kaldırarak bilerek ürettik.

API anahtarı `${CLICKSTACK_API_KEY:?...}` ile terminalinizdeki değişkenden okunur. Değişken ayarlı değilse Docker Compose servisi başlatmak yerine açık bir hata mesajıyla durur. Bu kontrol `docker compose logs` ve `docker compose down` gibi komutlar için de geçerlidir. Bu komutları da değişkenin ayarlı olduğu bir terminalde çalıştırın.

## 6.5 Çalıştıralım

ClickStack'in çalıştığından ve API anahtarının ayarlı olduğundan emin olun:

```bash
cd ornekler/bolum-06-python
export CLICKSTACK_API_KEY=<Ingestion API key>
docker compose up -d --build
```

İlk çalıştırmada imaj oluşturulacağı için bir iki dakika sürebilir. Bittiğinde servisin log'larına bakalım:

```bash
docker compose logs katalog
```

```text
katalog-1  | [2026-12-20 23:03:37 +0000] [1] [INFO] Starting gunicorn 27.0.1
katalog-1  | [2026-12-20 23:03:37 +0000] [1] [INFO] Listening at: http://0.0.0.0:5000 (1)
katalog-1  | [2026-12-20 23:03:37 +0000] [1] [INFO] Using worker: sync
katalog-1  | [2026-12-20 23:03:37 +0000] [13] [INFO] Booting worker with pid: 13
katalog-1  | [2026-12-20 23:03:37 +0000] [20] [INFO] Booting worker with pid: 20
```

Uygulama hazır. Birkaç istek gönderelim:

```bash
curl -s localhost:5000/kitaplar/1
```

```text
{"ad":"İnce Memed","fiyat":320.0,"id":1,"stok":40,"yazar":"Yaşar Kemal"}
```

Tek tek istek göndermek yerine `trafik.sh` betiğini kullanalım. Betik, bütün uç noktalara karışık istekler gönderir ve her birinin cevap kodunu yazar:

```bash
./trafik.sh 60
```

```text
GET  /kitaplar                    200
GET  /kitaplar/99                 404
POST /kitaplar/5/satin-al         200
POST /kitaplar/2/satin-al         200
GET  /kitaplar                    200
GET  /kitaplar/5                  200
...
GET  /hata                        500
GET  /yavas                       200
```

Kitap numaraları rastgele seçildiği için sizin listeniz farklı olacak.

### ClickHouse'ta neler var?

Önce ham veriye bakalım. Katalog servisinin ürettiği span'leri adlarına göre gruplayalım:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT SpanName, SpanKind, ScopeName, count() AS adet
  FROM otel_traces WHERE ServiceName = 'katalog'
  GROUP BY ALL ORDER BY SpanName"
```

```text
   ┌─SpanName───────────────────────────────┬─SpanKind─┬─ScopeName─────────────────────────────┬─adet─┐
1. │ GET /hata                              │ Server   │ opentelemetry.instrumentation.flask   │    6 │
2. │ GET /kitaplar                          │ Server   │ opentelemetry.instrumentation.flask   │    7 │
3. │ GET /kitaplar/<int:kitap_id>           │ Server   │ opentelemetry.instrumentation.flask   │   31 │
4. │ GET /yavas                             │ Server   │ opentelemetry.instrumentation.flask   │    5 │
5. │ POST /kitaplar/<int:kitap_id>/satin-al │ Server   │ opentelemetry.instrumentation.flask   │   16 │
6. │ SELECT                                 │ Client   │ opentelemetry.instrumentation.psycopg │   43 │
7. │ UPDATE                                 │ Client   │ opentelemetry.instrumentation.psycopg │   16 │
8. │ stok düş                               │ Internal │ katalog.satis                         │   16 │
   └────────────────────────────────────────┴──────────┴───────────────────────────────────────┴──────┘
```

Kodumuza dokunmadan:

- Flask enstrümantasyonu her HTTP isteği için bir **Server** span'i oluşturdu. Span adı, gerçek adres (`/kitaplar/3`) değil, **rota şablonu** (`/kitaplar/<int:kitap_id>`). Bu bilinçli bir tercih: Her kitap için ayrı bir span adı olsaydı, Bölüm 1'de konuştuğumuz yüksek kardinalite sorunu yaşanırdı. Gerçek adres span'in `url.path` attribute'unda duruyor.
- psycopg enstrümantasyonu her veritabanı sorgusu için bir **Client** span'i oluşturdu. Sorgu metninin tamamı `db.query.text` attribute'unda.
- `stok düş` span'i ise bizim elle eklediğimiz span. Onu 6.7'de yazacağız.

> **Not:** Bu tablo, bölümdeki bütün adımları sırasıyla bir kez uyguladıktan sonra, yani ilk `curl` isteği, `trafik.sh 60` ve 6.7'deki dört satın alma isteğinden sonra alındı. `trafik.sh` hangi uç noktaya kaç istek göndereceğini sabit bir sırayla seçer. Adımları aynen izlediyseniz sizin sayılarınız da aynı olur.

Bir şeye dikkat edin: `GET /kitaplar/99` isteği 404 döndü ama span'i hata olarak işaretlenmedi. OpenTelemetry'nin anlamsal kurallarına göre bir **sunucu** span'i yalnızca 5xx cevaplarda hatadır. 404, sunucunun doğru çalıştığını, ama istenen şeyin olmadığını gösterir. Bir **istemci** span'i için ise 4xx de hatadır, çünkü istemci açısından istek başarısız olmuştur.

### Log'lar

Arayüzde **Search** ekranını açın, kaynak olarak **Logs**'u seçin ve arama kutusuna `ServiceName:"katalog"` yazın. Tırnak işaretleri önemli: Tırnaksız `ServiceName:katalog` araması "adında katalog geçen" bütün servisleri, yani Bölüm 5'teki Demo Mağaza'nın `katalog-api` servisini de getirir. Tırnak, **tam eşleşme** demektir. Arama sözdizimini Bölüm 10'da ayrıntılı göreceğiz.

![Katalog servisinin log'ları: info, warn ve error seviyelerinde](gorseller/bolum-06/01-katalog-loglari.png)

Uygulamanın `log.info(...)`, `log.warning(...)` ve `log.error(...)` ile yazdığı her satır burada. Seviyeleri de doğru: `info`, `warn`, `error`. Flask'ın yakalanmamış istisnalar için yazdığı `Exception on /hata [GET]` satırı da gelmiş.

En değerli kısım görünmüyor ama orada: Bu log'ların her biri, yazıldığı isteğin trace'ine bağlı. Herhangi bir satıra tıkladığınızda Bölüm 4'teki gibi **View Trace** düğmesini göreceksiniz. ClickHouse'ta da kontrol edebiliriz:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT SeverityText, Body, TraceId != '' AS trace_bagli
  FROM otel_logs WHERE ServiceName = 'katalog'
  ORDER BY Timestamp DESC LIMIT 4"
```

```text
   ┌─SeverityText─┬─Body────────────────────────────────────┬─trace_bagli─┐
1. │ warn         │ Stokta kalmadı: kitap 5                 │           1 │
2. │ warn         │ Stokta kalmadı: kitap 5                 │           1 │
3. │ info         │ Satış yapıldı: Sefiller (kalan stok: 0) │           1 │
4. │ info         │ Satış yapıldı: Sefiller (kalan stok: 1) │           1 │
   └──────────────┴─────────────────────────────────────────┴─────────────┘
```

`logging` enstrümantasyonu, Python'un standart `logging` modülüyle yazılan her kaydı OpenTelemetry log'una dönüştürür ve o an etkin olan span'in `TraceId` ve `SpanId` değerlerini ekler. Uygulamanın kodunda bunun için bir şey yapmadık.

> **Dikkat:** Python'un `logging` modülü, siz aksini söylemedikçe yalnızca `WARNING` ve üzerindeki kayıtları işler. `app.py`'de `logging.basicConfig(level=logging.INFO, ...)` satırı bu yüzden var. Bu ayar olmasaydı `info` log'ları ne konsolda görünür ne ClickStack'e giderdi.

> **Dikkat:** İnternetteki birçok örnekte, Python log'larını göndermek için `OTEL_PYTHON_LOGGING_AUTO_INSTRUMENTATION_ENABLED=true` değişkenini ayarlamanız söylenir. Bu bölümdeki sürümlerde bu değişken **kullanımdan kalkmış** durumda. Ayarlandığında uygulama başlarken şu uyarıyı veriyor:
>
> ```text
> Skipping installation of LoggingHandler from `opentelemetry-instrumentation-logging` to avoid duplicate logs.
> The SDK's deprecated LoggingHandler is already active (OTEL_PYTHON_LOGGING_AUTO_INSTRUMENTATION_ENABLED=true).
> To migrate, unset this environment variable. The SDK's handler will be removed in a future release.
> ```
>
> Bizim uygulamamızda bu değişken ayarlıyken trace'ler geldi ama **tek bir log bile gelmedi**. Değişkeni kaldırdığımızda log'lar `opentelemetry-instrumentation-logging` paketi üzerinden sorunsuz geldi. Bu değişkeni kullanmayın.

## 6.6 Anlamsal kurallarda geçiş dönemi

Bölüm 4'te HTTP isteklerini anlatırken `http.request.method`, `http.response.status_code` gibi attribute adları kullanmıştık. Bunlar OpenTelemetry'nin **güncel ve kararlı** anlamsal kurallarıdır. Ancak bu adlar birkaç yıl önce değişti. Eskiden aynı bilgiler `http.method`, `http.status_code` gibi adlarla yazılıyordu. Veritabanı tarafında da `db.statement` yerini `db.query.text`'e, `db.system` yerini `db.system.name`'e bıraktı.

Python'un Flask ve psycopg enstrümantasyonları, bu bölümdeki sürümlerde **varsayılan olarak hâlâ eski adları** kullanıyor. `OTEL_SEMCONV_STABILITY_OPT_IN` ayarı olmadan çalıştırdığımızda bir `UPDATE` span'inin attribute'ları şöyleydi:

```text
{'db.name':'kitapci','db.statement':'UPDATE kitaplar SET stok = stok - 1 WHERE id = %s AND stok > 0 RETURNING ad, stok',
 'db.system':'postgresql','db.user':'kitapci','net.peer.name':'postgres','net.peer.port':'5432'}
```

`OTEL_SEMCONV_STABILITY_OPT_IN: http,database` ayarıyla ise aynı span:

```text
{'db.namespace':'kitapci','db.query.text':'UPDATE kitaplar SET stok = stok - 1 WHERE id = %s AND stok > 0 RETURNING ad, stok',
 'db.system.name':'postgresql','server.address':'postgres','server.port':'5432'}
```

Bu ayar neden önemli? Çünkü farklı dillerde yazılmış servisleriniz aynı bilgiyi **aynı adla** göndermezse, sorgu yazmak ve dashboard kurmak zorlaşır. "Bütün servislerde 5xx dönen istekler" diye bir grafik çizmek istediğinizde, bir serviste `http.status_code`, diğerinde `http.response.status_code` aramak zorunda kalırsınız. Güncel adları seçmek, bu karmaşayı baştan önler.

`OTEL_SEMCONV_STABILITY_OPT_IN` üç tür değer alır:

- `http` (ya da `database`): Yalnızca yeni adları üret.
- `http/dup` (ya da `database/dup`): Hem eski hem yeni adları birlikte üret. Eski adlara dayanan dashboard'larınız varken geçiş için kullanışlıdır.
- Hiçbiri: Yalnızca eski adlar (şu anki varsayılan).

> **İpucu:** Bu ayar dile ve enstrümantasyon paketine göre farklı davranabilir. Yeni bir dil ya da kütüphane eklediğinizde, ilk iş birkaç span'in attribute'larına bakıp hangi adları kullandığını kontrol edin. Bunun için ClickHouse'ta `SELECT SpanAttributes FROM otel_traces WHERE ServiceName = '...' LIMIT 5` yeterli.

## 6.7 Elle enstrümantasyon: İş bilgilerini eklemek

Otomatik enstrümantasyon bize "bir POST isteği geldi, bir UPDATE sorgusu çalıştı" dedi. Ama satın alma işleminin iş mantığı açısından ne olduğunu söylemedi: Hangi kitap? Kaç tane kaldı? Stok tükendi mi? Bu bilgileri `ozel.py` dosyasında elle ekliyoruz.

```python
from opentelemetry import metrics, trace

tracer = trace.get_tracer("katalog.satis")
meter = metrics.get_meter("katalog.satis")

satis_sayaci = meter.create_counter(
    "kitapci.satis", unit="{kitap}", description="Satılan kitap sayısı")


class StokYok(Exception):
    pass


def satin_al(sorgu, kitap_id):
    with tracer.start_as_current_span("stok düş") as span:
        span.set_attribute("kitap.id", kitap_id)
        satirlar = sorgu(
            "UPDATE kitaplar SET stok = stok - 1 WHERE id = %s AND stok > 0 RETURNING ad, stok",
            kitap_id)
        if not satirlar:
            span.add_event("stok tükendi")
            log.warning("Stokta kalmadı: kitap %s", kitap_id)
            raise StokYok(f"Kitap {kitap_id} stokta yok")
        ad, kalan = satirlar[0]
        span.set_attribute("kitap.kalan_stok", kalan)
        satis_sayaci.add(1, {"kitap.ad": ad})
        log.info("Satış yapıldı: %s (kalan stok: %d)", ad, kalan)
        return {"kitap": ad, "kalan_stok": kalan}
```

Burada yalnızca `opentelemetry-api` paketini kullanıyoruz. SDK'yı kurmak, exporter'ı ayarlamak gibi işler `opentelemetry-instrument`'ın görevi. Kodumuz yalnızca "şu adla bir span aç, şu bilgiyi ekle" diyor. Bu ayrım önemli: Uygulama `opentelemetry-instrument` olmadan çalıştırılırsa bu satırlar hata vermez, sadece hiçbir şey yapmaz.

Parça parça gidelim:

- **`trace.get_tracer("katalog.satis")`**: Span üreten bir nesne alır. Verdiğimiz ad, ClickStack'te span'in `ScopeName` alanında görünür. Bölüm 4'teki "scope" kavramı: Bu span'i kodun hangi parçası üretti?
- **`tracer.start_as_current_span("stok düş")`**: Yeni bir span açar ve onu "etkin span" yapar. `with` bloğu bitince span kapanır. Span, o an etkin olan span'in (Flask'ın oluşturduğu HTTP span'inin) **çocuğu** olur. Blok içinde çalışan veritabanı sorgusunun span'i de bu span'in çocuğu olur.
- **`span.set_attribute(...)`**: Span'e attribute ekler.
- **`span.add_event("stok tükendi")`**: Span'e zaman damgalı bir **olay (event)** ekler. Olaylar, bir span'in içinde belirli bir anda olan şeyleri işaretlemek içindir.
- **İstisna**: `with` bloğundan bir istisna çıkarsa, `start_as_current_span` onu kendiliğinden span'e kaydeder (`exception` olayı) ve span'in durumunu **Error** yapar. Biz ayrıca bir şey yazmadık.
- **`meter.create_counter(...)`** ve **`satis_sayaci.add(1, {...})`**: Bölüm 4'te elle gönderdiğimiz türden bir sayaç (sum) metriği. Her satışta bir artar ve kitabın adını attribute olarak taşır.

`app.py`'de `StokYok` istisnası yakalanıp kullanıcıya 409 cevabı döndürülür:

```python
@app.post("/kitaplar/<int:kitap_id>/satin-al")
def satin_al(kitap_id):
    try:
        return jsonify(ozel.satin_al(sorgu, kitap_id))
    except ozel.StokYok as e:
        return jsonify({"hata": str(e)}), 409
```

### Arayüzde

Başarılı bir satın alma isteğinin trace'ini açalım. **Search** ekranında kaynak olarak **Traces**'i seçip `SpanName:"stok düş"` arayın ve bir satıra tıklayın:

![Satın alma trace'i: HTTP span'i, onun içinde "stok düş" span'i ve UPDATE sorgusu](gorseller/bolum-06/02-ozel-span.png)

Şelale görünümünde üç span ve bir log var: En üstte Flask'ın HTTP span'i, onun içinde bizim `stok düş` span'imiz, onun da içinde psycopg'nin `UPDATE` span'i. Yeşil işaret, `Satış yapıldı` log'u. Sağ panelde `stok düş` span'inin attribute'ları görünüyor: `kitap.id` ve `kitap.kalan_stok`. Otomatik ve elle enstrümantasyon tek bir trace'te, iç içe.

Şimdi `Sefiller`'i stoğu bitene kadar satın alalım. Veritabanı bu kitaptan yalnızca üç tane ile başladı:

```bash
for i in 1 2 3 4; do curl -s -X POST localhost:5000/kitaplar/5/satin-al; done
```

```text
{"kalan_stok":1,"kitap":"Sefiller"}
{"kalan_stok":0,"kitap":"Sefiller"}
{"hata":"Kitap 5 stokta yok"}
{"hata":"Kitap 5 stokta yok"}
```

Bizim denememizde `trafik.sh` bu kitaptan bir tane satın almıştı, bu yüzden stok 2'den başladı. Kitap numaralarını rastgele seçtiği için sizde bu sayı farklı olabilir. Önemli olan, son isteklerin `stokta yok` cevabı alması.

Hata alan isteğin trace'i:

![Stok tükendi: hata durumundaki "stok düş" span'i, olaylar ve istisna ayrıntısı](gorseller/bolum-06/03-stok-tukendi-hatasi.png)

`stok düş` span'i kırmızı ve yanında hata simgesi var. Üst satırda `1 error` yazıyor. Span'in üzerindeki iki küçük baklava, eklediğimiz iki olayı gösteriyor: `stok tükendi` ve `exception`. Sağ paneldeki **Exception** bölümünde istisnanın türü (`ozel.StokYok`), mesajı ve hangi dosyanın hangi satırında oluştuğunu gösteren yığın izi (stack trace) var. Sarı uyarı simgeli satır ise `Stokta kalmadı` log'u.

HTTP span'inin hata olarak işaretlenmediğine dikkat edin: Uygulama istisnayı yakalayıp 409 döndürdü, yani sunucu açısından bir 5xx hatası yok. Hata, onu gerçekten yaşayan iş adımında, `stok düş` span'inde kayıtlı. İyi enstrümantasyon, hatayı oluştuğu yerde gösterir.

### Metrik

Sayaç metriğimiz `otel_metrics_sum` tablosunda:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT TimeUnix, Attributes['kitap.ad'] AS kitap, Value,
         ResourceAttributes['service.instance.id'] AS ornek
  FROM otel_metrics_sum WHERE MetricName = 'kitapci.satis'
  ORDER BY TimeUnix DESC LIMIT 6"
```

```text
   ┌────────────TimeUnix─┬─kitap───────────────────────┬─Value─┬─ornek────────────────────────────────┐
1. │ 2026-12-20 23:07:37 │ Kürk Mantolu Madonna        │     3 │ 27111949-baa4-45c5-83df-4e4e0ce9d3fd │
2. │ 2026-12-20 23:07:37 │ Kürk Mantolu Madonna        │     2 │ 2d07005e-4b78-43f3-9b66-b1582d7cd673 │
3. │ 2026-12-20 23:07:37 │ Tutunamayanlar              │     3 │ 2d07005e-4b78-43f3-9b66-b1582d7cd673 │
4. │ 2026-12-20 23:07:37 │ Sefiller                    │     1 │ 27111949-baa4-45c5-83df-4e4e0ce9d3fd │
5. │ 2026-12-20 23:07:37 │ Saatleri Ayarlama Enstitüsü │     1 │ 27111949-baa4-45c5-83df-4e4e0ce9d3fd │
6. │ 2026-12-20 23:07:37 │ Tutunamayanlar              │     1 │ 27111949-baa4-45c5-83df-4e4e0ce9d3fd │
   └─────────────────────┴─────────────────────────────┴───────┴──────────────────────────────────────┘
```

Aynı kitap için iki satır görüyorsunuz, çünkü Gunicorn'un iki worker'ı var ve her biri kendi sayacını tutuyor. `service.instance.id` ikisini birbirinden ayırıyor. "Kürk Mantolu Madonna'dan toplam kaç tane satıldı?" sorusunun cevabı iki worker'ın son değerlerinin toplamı: 3 + 2 = 5. Bu toplama işini Bölüm 12'de ClickStack'in grafik oluşturucusuna yaptıracağız.

Otomatik enstrümantasyon da metrik üretti: `http.server.request.duration` (istek süresi histogramı), `db.client.operation.duration` (sorgu süresi) ve `http.server.active_requests` (o an işlenen istek sayısı) bunlardan bazıları.

> **İpucu:** Metrik attribute'larına ne koyduğunuza dikkat edin. `kitap.ad` burada iyi bir seçim, çünkü kitap sayısı sınırlı. Ama `musteri.id` gibi binlerce farklı değeri olan bir attribute'u metriğe eklerseniz, her müşteri için ayrı bir zaman serisi oluşur. Bölüm 1'de konuştuğumuz kardinalite sorunu, en çok metriklerde can yakar. Yüksek kardinaliteli bilgiler span attribute'larına aittir.

## 6.8 Telemetri gelmiyorsa

Enstrümantasyon ilk denemede her zaman çalışmaz. Sorunu adım adım daraltmak için şu sırayı izleyin.

**1. Uygulama telemetri üretiyor mu?** Exporter'ı geçici olarak `console` yapın. SDK, telemetriyi göndermek yerine uygulamanın standart çıktısına yazar:

```bash
docker compose run --rm -e OTEL_TRACES_EXPORTER=console -e OTEL_METRICS_EXPORTER=none \
  -e OTEL_LOGS_EXPORTER=none -p 127.0.0.1:5001:5000 katalog
```

Başka bir terminalde `curl localhost:5001/kitaplar/2` çalıştırın. İlk terminalde şuna benzer bir span görmelisiniz:

```text
    "name": "GET /kitaplar/<int:kitap_id>",
    "context": {
        "trace_id": "0xeb9af8d02320812a156c6c96f0e8fbff",
        "span_id": "0xc72fbe57aa71b2ea",
        "trace_state": "[]"
    },
    "kind": "SpanKind.SERVER",
    "parent_id": null,
```

Span burada görünmüyorsa sorun uygulamada ya da enstrümantasyondadır: `opentelemetry-instrument` ile başlatılmış mı? Enstrümantasyon paketleri kurulu mu? Çıkmak için `Ctrl+C`'ye basın.

**2. Telemetri gönderiliyor mu?** SDK, gönderemediği veriler için uygulama log'larına uyarı yazar. `docker compose logs katalog` çıktısında `Failed to export` ya da `Transient error` geçen satırlar arayın. En sık iki sebep:

| Belirti | Sebep |
|---|---|
| `Failed parsing HTTP/2 ... Trying to connect an http1.x server` | Protokol ile port uyuşmuyor (6.4'teki uyarı) |
| `Failed to export spans batch code: 401, reason: Unauthorized` | API anahtarı yanlış ya da `authorization=` öneki eksik |
| `Failed to establish a new connection: [Errno 111] Connection refused` | Adres yanlış. Container'ın içinden `localhost:4318`'e bağlanmaya çalışıyor olabilirsiniz. Adres `clickstack` olmalı ve container `clickstack-ag` ağında olmalı. |

**3. Collector kabul ediyor mu?** Bölüm 3'teki `test-logu-gonder.sh` betiği aynı anahtarla çalışıyorsa, Collector'da sorun yoktur.

**4. Veri ClickHouse'ta mı?** Bölüm 4'teki gibi doğrudan tabloya bakın. Veri tabloda var ama arayüzde görünmüyorsa, büyük ihtimalle zaman aralığı ya da bir filtre yüzündendir.

## 6.9 ClickStack'in kendi Python paketi hakkında

ClickStack belgeleri, Python için standart OpenTelemetry paketleri yerine `hyperdx-opentelemetry` adlı bir paket önerir. Bu paket standart OpenTelemetry'nin üzerine kurulu ince bir katmandır. API anahtarını `HYPERDX_API_KEY` adlı bir değişkenden okumak ve HTTP isteklerinin başlıklarını ve gövdelerini yakalamak (`HYPERDX_ENABLE_ADVANCED_NETWORK_CAPTURE`) gibi kolaylıklar ekler.

Bu kitapta bu paketi kullanmadık. İki sebebimiz var:

1. **Taşınabilirlik.** Standart paketler ve `OTEL_*` değişkenleri, hangi gözlemlenebilirlik aracını kullanırsanız kullanın aynıdır. Bir gün ClickStack'ten başka bir araca geçerseniz ya da aynı veriyi iki yere gönderirseniz, uygulamanızda değiştirmeniz gereken tek şey adres ve anahtar olur.
2. **Uyumluluk.** Aralık 2026'da yaptığımız denemede, paketin en güncel sürümü (`hyperdx-opentelemetry==0.4.0`, Temmuz 2026) temiz bir ortamda kurulduğunda **hiç çalışmadı**. Paket, OpenTelemetry SDK'sının 2.0'dan küçük her sürümünü kabul ettiğini beyan ediyor. Bu yüzden `pip`, 4 Aralık 2026'da çıkan SDK 1.46'yı kuruyor. Ancak SDK 1.46'da paketin kullandığı bir sınıf kaldırılmış. Sonuç:

   ```text
   ImportError: cannot import name 'LoggingHandler' from 'opentelemetry.sdk._logs'
   ```

   `opentelemetry-instrument` ile başlatılan uygulamada bu hata, OpenTelemetry'nin hiç başlatılamamasına yol açtı ve hiçbir trace ya da log gelmedi. Aynı denemeyi SDK 1.45 ve önceki sürümlerle yaptığımızda paket sorunsuz yüklendi.

Bu tür uyumsuzluklar açık kaynak dünyasında sık yaşanır ve genellikle kısa sürede düzeltilir. Siz bu satırları okurken paketin yeni bir sürümü çıkmış olabilir. Ama ders kalıcı: **Telemetri kütüphanelerinin sürümlerini sabitleyin** ve bir sürümü yükseltirken telemetrinin hâlâ geldiğini kontrol edin. Gözlemlenebilirlik araçlarının sessizce bozulması, en kötü bozulma türüdür. Sistemi izleyen şey çalışmayı bıraktığında, bunu söyleyecek kimse kalmaz.

## Uygulamayı durdurmak

```bash
docker compose down
```

Bu komut katalog ve PostgreSQL container'larını siler. Veritabanı için kalıcı bir volume tanımlamadık. Uygulamayı yeniden başlattığınızda stoklar başlangıç değerlerine döner. ClickStack'e gönderilen telemetri ise ClickStack'te kalır. Bölüm 7'de bu uygulamaya ikinci bir servis ekleyeceğiz. Uygulamayı açık bırakabilir ya da o bölümde yeniden başlatabilirsiniz.

## Özet

- **Otomatik enstrümantasyon**, kütüphanelere dışarıdan kanca takarak HTTP, veritabanı ve log telemetrisini kod değiştirmeden üretir. **Elle enstrümantasyon**, yalnızca sizin bilebileceğiniz iş bilgilerini ekler. İkisi birlikte kullanılır.
- Python'da otomatik enstrümantasyon: `opentelemetry-distro` + `opentelemetry-exporter-otlp` + `opentelemetry-bootstrap -a install` + uygulamayı `opentelemetry-instrument` ile başlatmak.
- SDK, standart **`OTEL_*` ortam değişkenleriyle** yapılandırılır. ClickStack için anahtar `OTEL_EXPORTER_OTLP_HEADERS=authorization=<anahtar>` ile verilir.
- Python'da varsayılan protokol **gRPC**'dir. 4318 portunu kullanıyorsanız `OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf` ayarını unutmayın.
- Python log'ları trace bağlamıyla birlikte otomatik gönderilir. Kullanımdan kalkan `OTEL_PYTHON_LOGGING_AUTO_INSTRUMENTATION_ENABLED` değişkenini **ayarlamayın**. Log seviyesini `logging` ile yapılandırmayı unutmayın.
- Python enstrümantasyonları varsayılan olarak **eski anlamsal kuralları** kullanır. `OTEL_SEMCONV_STABILITY_OPT_IN=http,database` ile güncel adlara geçin.
- Elle enstrümantasyonda `tracer.start_as_current_span` span açar, `set_attribute` bilgi ekler, `add_event` olay işaretler. Bloktan çıkan istisna span'e kendiliğinden kaydedilir.
- Metrik attribute'larında **düşük kardinalite** kuralına uyun.
- Telemetri gelmiyorsa: Önce `console` exporter ile üretimi, sonra uygulama log'larıyla gönderimi, sonra Collector'ı, en son ClickHouse'u kontrol edin.

## Kendinizi sınayın

1. Flask enstrümantasyonu span adı olarak neden `/kitaplar/3` değil de `/kitaplar/<int:kitap_id>` kullanıyor?
2. Bir sunucu span'i 404 döndüğünde neden hata olarak işaretlenmez? Aynı istek bir istemci span'inde nasıl işaretlenir?
3. Python uygulamanız `OTEL_EXPORTER_OTLP_ENDPOINT=http://clickstack:4318` ile ayarlı ama hiç veri gelmiyor ve log'larda `Failed parsing HTTP/2` hatası var. Neyi düzeltirsiniz?
4. `stok düş` span'i hata durumundayken HTTP span'i neden hata durumunda değil? Bu doğru bir davranış mı?
5. Her müşterinin yaptığı alışveriş sayısını izlemek istiyorsunuz. Bunu `musteri.id` attribute'lu bir sayaç metriğiyle mi, yoksa span attribute'uyla mı yaparsınız? Neden?
