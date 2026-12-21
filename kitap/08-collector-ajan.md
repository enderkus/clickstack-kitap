# Bölüm 8 — OpenTelemetry Collector: Ajan Olarak Çalıştırmak

Şimdiye kadar bütün telemetri doğrudan ClickStack'e gitti: Uygulamalarımız ClickStack'in Collector'ına bağlandı ve API anahtarını kendileri gönderdi. Bu yol başlamak için idealdir, ama gerçek bir sistemde çoğu zaman yetmez. OpenTelemetry bilmeyen bir uygulamanın yalnızca dosyaya yazdığı log'ları nasıl toplayacaksınız? Sunucunun CPU ve bellek kullanımını kim ölçecek? Kredi kartı numarası içeren bir log satırını, ClickStack'e ulaşmadan kim maskeleyecek? ClickStack birkaç dakikalığına ulaşılamaz olursa o sırada üretilen telemetriye ne olacak?

Bu soruların ortak cevabı, uygulamalarınızın yanında çalışan ikinci bir Collector'dır: **ajan (agent)**. Bu bölümde bir ajan kuracak, onu üç farklı kaynaktan veri toplayacak şekilde yapılandıracak ve gerçekten işe yarayıp yaramadığını bir kesinti deneyiyle sınayacağız.

**Bu bölümde:**

- Ajan ve ağ geçidi (gateway) rollerini,
- Collector yapılandırmasının yapısını: receiver, processor, exporter, pipeline,
- Dosyadaki düz metin log'ları okuyup ayrıştırmayı,
- Sunucu metriklerini toplamayı,
- Kişisel verileri Collector'da maskelemeyi,
- Kuyruk, yeniden deneme ve kalıcı depolamayı, bir kesinti deneyiyle birlikte,
- Collector'ın güncel sürümlerindeki ad değişikliklerini,
- ClickStack'in kendi Collector'ının perde arkasında ne yaptığını öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-08-collector/`

| Dosya | Ne yapar? |
|---|---|
| `docker-compose.yml` | Ajanı ve log'unu dosyaya yazan "eski" uygulamayı başlatır |
| `ajan/config.yaml` | Ajanın yapılandırması |
| `eski-uygulama/log-yaz.sh` | Her saniye bir log satırını dosyaya yazan basit bir betik |
| `ajana-log-gonder.sh` | Ajana API anahtarı olmadan bir OTLP log'u gönderir |
| `dogrula.sh` | Yapılandırmayı Collector'ı başlatmadan doğrular |
| `kesinti-deneyi.sh` | ClickStack'i kısa süre durdurup veri kaybı olup olmadığını ölçer |

## 8.1 Ajan ve ağ geçidi

OpenTelemetry Collector iki farklı rolde çalışabilir:

- **Ajan (agent)**: Verinin kaynağına yakın çalışır. Uygulamayla aynı makinede, aynı Kubernetes düğümünde ya da uygulamanın yanında bir "sidecar" container olarak. Uygulamaların gönderdiği veriyi alır, yerel log dosyalarını okur, makinenin metriklerini toplar.
- **Ağ geçidi (gateway)**: Merkezde çalışır. Ajanlardan ve uygulamalardan gelen veriyi toplar ve veritabanına yazar.

```mermaid
flowchart LR
    subgraph Sunucu[Uygulama sunucusu]
        A1[Uygulama<br/>OTLP] --> AJ[Ajan Collector]
        LOG[(Log dosyası)] --> AJ
        HOST[CPU, bellek, disk] --> AJ
    end
    AJ -->|OTLP + API anahtarı| GW[ClickStack Collector<br/>ağ geçidi]
    GW --> CH[(ClickHouse)]
```

ClickStack'in kendi Collector'ı **ağ geçidi** rolündedir. ClickStack belgeleri de bunu açıkça söyler ve ajan rolü için OpenTelemetry projesinin standart **contrib** dağıtımını önerir. Biz de öyle yapacağız: `otel/opentelemetry-collector-contrib` imajını ajan olarak çalıştıracağız.

Bir benzetme: Ağ geçidi bir şehrin ana postanesidir. Ajan ise mahallenizdeki şubedir. Mektubunuzu şubeye verirsiniz. Şube mektupları toplar, adresleri kontrol eder, kendi damgasını vurur ve ana postaneye toplu hâlde gönderir. Ana postane kısa bir süre kapalı olsa bile şube mektupları bekletir, siz yine mektubunuzu bırakabilirsiniz.

Ajanın getirdiği kazançlar:

1. **Uygulamalar API anahtarını bilmek zorunda kalmaz.** Anahtar yalnızca ajanda durur.
2. **OpenTelemetry bilmeyen kaynaklar** da toplanabilir: log dosyaları, sunucu metrikleri, sistem günlükleri.
3. **Veri, kaynağında işlenir**: maskeleme, zenginleştirme, filtreleme.
4. **Dayanıklılık**: Ağ geçidine ulaşılamadığında veri kuyrukta bekler.

## 8.2 Örnek senaryo

Bu bölümün `docker-compose.yml`'si iki servis başlatır:

- **eski-uygulama**: OpenTelemetry'den haberi olmayan, log'larını yalnızca bir dosyaya, düz metin olarak yazan bir ödeme uygulamasını taklit eder. Her saniye şuna benzer bir satır yazar:

  ```text
  2026-12-20T23:27:15Z [ERROR] odeme: Kart reddedildi kart=4111-1111-1111-1018 musteri=ayse.yilmaz@example.com tutar=766.18
  ```

  Satırda bir kredi kartı numarası ve bir e-posta adresi var. Bu tür verilerin bir gözlemlenebilirlik sistemine düz metin olarak girmesi, kişisel verilerin korunması açısından ciddi bir sorundur.

- **ajan**: Bu dosyayı okuyan, sunucunun metriklerini toplayan ve uygulamalardan OTLP kabul eden Collector.

İki servis, log dosyasını `loglar` adlı ortak bir Docker volume'u üzerinden paylaşır. Eski uygulama bu volume'a yazar, ajan aynı volume'u salt okunur olarak bağlar.

## 8.3 Collector yapılandırmasının anatomisi

Bir Collector yapılandırması dört bölümden ve bunları birbirine bağlayan bir `service` bölümünden oluşur:

| Bölüm | Görevi | Bizim örneğimizde |
|---|---|---|
| `receivers` | Veriyi alır ya da toplar | `otlp`, `file_log`, `host_metrics` |
| `processors` | Veriyi işler | `memory_limiter`, `resource`, `transform`, `resource_detection` |
| `exporters` | Veriyi gönderir | `otlp_http` (ClickStack'e) |
| `extensions` | Veri yolunun dışındaki yardımcılar | `health_check`, `file_storage` |
| `service.pipelines` | Hangi alıcının verisi hangi işlemcilerden geçip hangi göndericiye gidecek | Beş ayrı pipeline |

Bir bileşeni tanımlamak onu çalıştırmaz. Bileşen ancak bir **pipeline**'da kullanıldığında devreye girer. Pipeline'lar sinyal türüne göre ayrılır (`logs`, `traces`, `metrics`) ve aynı türden birden fazla pipeline'ı `logs/eski` gibi bir ekle adlandırabilirsiniz. Bileşen adları için de aynı kural geçerli: `file_log/eski`, "file_log türünde, eski adlı bir alıcı" demektir.

Bizim `service` bölümümüz:

```yaml
service:
  extensions: [health_check, file_storage]
  pipelines:
    logs/eski:
      receivers: [file_log/eski]
      processors: [memory_limiter, resource/eski, transform/maskele, resource_detection]
      exporters: [otlp_http/clickstack]
    metrics/host:
      receivers: [host_metrics]
      processors: [memory_limiter, resource_detection]
      exporters: [otlp_http/clickstack]
    traces:
      receivers: [otlp]
      processors: [memory_limiter]
      exporters: [otlp_http/clickstack]
    metrics:
      receivers: [otlp]
      processors: [memory_limiter]
      exporters: [otlp_http/clickstack]
    logs:
      receivers: [otlp]
      processors: [memory_limiter]
      exporters: [otlp_http/clickstack]
```

İşlemcilerin sırası önemlidir: Veri, listede yazıldığı sırayla işlemcilerden geçer. `memory_limiter`'ın her zaman **ilk** sırada olması önerilir. Collector belleği tükenmek üzereyken yeni veriyi reddederek kendini korur. Bu işi verinin üzerinde başka bir işlem yapılmadan önce yapmak gerekir.

### Alıcılar

**`otlp`** alıcısı, uygulamaların bağlanacağı OTLP uç noktalarını açar. ClickStack'teki gibi 4317 (gRPC) ve 4318 (HTTP). Burada bir kimlik doğrulama tanımlamadık: Ajana bağlanan her uygulamanın verisi kabul edilir. Ajan yalnızca güvendiğiniz bir ağda (aynı makinede ya da aynı Docker ağında) erişilebilir olmalı. Bizim örneğimizde ajanın 4318 portunu bilgisayarınıza `127.0.0.1:14318` olarak açtık. ClickStack zaten 4318'i kullandığı için farklı bir numara seçtik.

**`file_log/eski`** alıcısı, log dosyasını okur ve her satırı bir dizi **operatörden** geçirir:

```yaml
  file_log/eski:
    include: [/var/log/eski-uygulama/*.log]
    start_at: beginning
    storage: file_storage   # dosyada nerede kaldığını hatırla: yeniden başlayınca baştan okuma
    operators:
      # "2026-12-21T00:10:05Z [ERROR] odeme: Kart reddedildi ..." satırını parçalarına ayır
      - type: regex_parser
        regex: '^(?P<zaman>\S+) \[(?P<seviye>[A-Z]+)\] (?P<bilesen>[a-z]+): (?P<mesaj>.*)$'
        timestamp:
          parse_from: attributes.zaman
          layout_type: gotime
          layout: '2006-01-02T15:04:05Z07:00'
        severity:
          parse_from: attributes.seviye
      # Log gövdesi yalnızca mesaj kısmı olsun; zaman ve seviye zaten kendi alanlarında
      - type: move
        from: attributes.mesaj
        to: body
      - type: remove
        field: attributes.zaman
      - type: remove
        field: attributes.seviye
```

- `regex_parser`, satırı bir **düzenli ifadeyle** parçalara ayırır. `(?P<ad>...)` biçimindeki her grup, aynı adlı bir attribute olur: `zaman`, `seviye`, `bilesen`, `mesaj`.
- `timestamp` alt bölümü, `zaman` attribute'unu log'un gerçek zaman damgası yapar. `layout` Go dilinin tarih biçimi kuralıyla yazılır: `2006-01-02T15:04:05Z07:00`, "yıl-ay-gün, saat, saat dilimi" demektir. Bu adım çok önemli. Atlanırsa log'un zamanı, satırın yazıldığı an değil, Collector'ın onu okuduğu an olur. Bölüm 4'te zaman damgası eksik log'ların başına neler geldiğini görmüştük.
- `severity` alt bölümü, `seviye` attribute'unu log seviyesine çevirir. `ERROR`, `WARN`, `INFO` gibi yaygın değerleri kendiliğinden tanır.
- `move` ve `remove` operatörleri işi toparlar: Mesaj log'un gövdesine taşınır, artık gereksiz olan zaman ve seviye attribute'ları silinir. `bilesen` ise bir attribute olarak kalır.

`start_at: beginning`, dosyayı ilk kez gördüğünde baştan okumasını söyler. Varsayılan değer `end`'dir, yani yalnızca bundan sonra yazılan satırlar okunur. `storage` satırının neden hayati olduğunu 8.6'da göreceğiz.

**`host_metrics`** alıcısı, makinenin CPU, bellek, yük, disk ve ağ metriklerini 10 saniyede bir toplar. Container içinde çalıştığı için makinenin kök dizinini `/hostfs` olarak bağladık (`- /:/hostfs:ro`) ve `root_path: /hostfs` ile alıcıya oraya bakmasını söyledik. `system.cpu.utilization` ve `system.memory.utilization` metrikleri varsayılan olarak kapalı, onları açıkça etkinleştirdik.

> **Not:** Docker Desktop kullanıyorsanız (macOS ya da Windows), container'lar küçük bir sanal makinenin içinde çalışır. Bu durumda `host_metrics` sizin bilgisayarınızın değil, o sanal makinenin metriklerini toplar. Gerçek bir Linux sunucusunda ajan doğrudan makinenin kendisini ölçer.

### İşlemciler

```yaml
processors:
  memory_limiter:
    check_interval: 1s
    limit_mib: 200

  # host.name, os.type gibi resource attribute'larını ekler
  resource_detection:
    detectors: [env, system]

  resource/eski:
    attributes:
      - key: service.name
        value: eski-odeme
        action: upsert
      - key: deployment.environment.name
        value: gelistirme
        action: upsert

  # Kişisel verileri ClickStack'e ulaşmadan maskele
  transform/maskele:
    log_statements:
      - context: log
        statements:
          - replace_pattern(log.body, "\\d{4}-\\d{4}-\\d{4}-(\\d{4})", "****-****-****-$$1")
          - replace_pattern(log.body, "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+", "***@***")
```

- **`memory_limiter`**: Collector'ın kullanacağı belleği 200 MiB ile sınırlar.
- **`resource_detection`**: Resource attribute'larını kendiliğinden doldurur. `system` algılayıcısı `host.name` ve `os.type` ekler.
- **`resource/eski`**: Dosyadan okunan log'ların bir servis adı yok. Bölüm 4'te `service.name`'in en önemli alan olduğunu söylemiştik. Bu işlemci onu ekler.
- **`transform/maskele`**: **OTTL** (OpenTelemetry Transformation Language) adlı küçük bir dille yazılmış iki kural. `replace_pattern`, log gövdesinde bir düzenli ifadeyle eşleşen kısmı değiştirir. İlk kural kart numarasının son dört hanesi dışındakileri, ikinci kural e-posta adreslerini gizler. `$$1`, düzenli ifadedeki ilk parantez grubunu (son dört haneyi) geri koyar. Collector yapılandırmasında `$` işareti ortam değişkenleri için kullanıldığından, onu `$$` olarak yazıyoruz.

> **Perde arkası:** `host.name` neden container'ın kimliği değil de `kitapci-sunucu`? `system` algılayıcısı, Collector'ın çalıştığı ortamın makine adını okur. Container'ın içinde bu ad, container'ın kimliğidir (bizim ilk denememizde `c15c7b939ce7`). Metriklerde anlamlı bir makine adı görmek için `docker-compose.yml`'de container'a `hostname: kitapci-sunucu` adını verdik. Gerçek bir sunucuda ajanı doğrudan makinede (örneğin bir systemd servisi olarak) çalıştırdığınızda bu sorun yaşanmaz.

### Gönderici

```yaml
exporters:
  otlp_http/clickstack:
    endpoint: http://clickstack:4318
    headers:
      authorization: ${env:CLICKSTACK_API_KEY}
    # Veriyi biriktirip toplu gönder; ClickStack'e ulaşılamazsa kuyrukta beklet ve yeniden dene
    sending_queue:
      enabled: true
      queue_size: 5000
      storage: file_storage   # kuyruğu diskte tut: ajan yeniden başlasa da kaybolmasın
      batch:
        flush_timeout: 5s
        min_size: 1000
        max_size: 10000
    retry_on_failure:
      enabled: true
      max_elapsed_time: 10m
```

API anahtarı burada, ajanın ortam değişkeninden okunuyor (`${env:CLICKSTACK_API_KEY}`). Ajana veri gönderen uygulamaların anahtarı bilmesine gerek yok.

`sending_queue` bölümü veriyi bir kuyrukta biriktirir ve `batch` ayarlarına göre toplu hâlde gönderir: En az 1000 kayıt birikince ya da en geç 5 saniyede bir. Bölüm 5'te ClickHouse'un az sayıda büyük INSERT'i sevdiğini görmüştük. `retry_on_failure`, gönderim başarısız olursa artan aralıklarla 10 dakikaya kadar yeniden denemeyi sağlar.

## 8.4 Collector'ın güncel sürümlerinde ad değişiklikleri

İnternetteki örneklerin, ClickStack belgeleri dahil, büyük çoğunluğunda bileşen adları `filelog`, `hostmetrics`, `otlphttp`, `resourcedetection` biçimindedir. Biz `file_log`, `host_metrics`, `otlp_http`, `resource_detection` yazdık. Sebebi, kullandığımız Collector sürümünün (0.167.0) bu adları değiştirmiş olması. Eski adlar hâlâ çalışıyor, ama her biri için açılışta bir uyarı yazılıyor:

```text
warn  builders/builders.go:40  "filelog" alias is deprecated; use "file_log" instead
warn  builders/builders.go:40  "hostmetrics" alias is deprecated; use "host_metrics" instead
warn  builders/builders.go:40  "otlphttp" alias is deprecated; use "otlp_http" instead
warn  builders/builders.go:40  "resourcedetection" alias is deprecated; use "resource_detection" instead
```

İkinci değişiklik `batch` işlemcisiyle ilgili. Pek çok örnekte veriyi toplu göndermek için `processors` altına bir `batch` işlemcisi eklenir. Bu sürümde o işlemci de kullanımdan kalkmış:

```text
warn  batchprocessor@v0.167.0/batch_processor.go:172  The batch processor is deprecated.
      Use exporter-level batching or the queue_batch processor.
```

Bu yüzden toplu gönderimi, yukarıda gördüğünüz gibi göndericinin kendi `sending_queue.batch` ayarlarıyla yaptık.

> **İpucu:** Bir Collector yapılandırmasını çalıştırmadan doğrulamak için `validate` komutunu kullanın. `dogrula.sh` betiği bunu yapar:
>
> ```bash
> ./dogrula.sh
> ```
>
> ```text
> Yapılandırma geçerli.
> ```
>
> Doğrulama katıdır. Örneğin `flush_timeout` yerine yanlışlıkla `flush_zaman` yazdığımızda şu hatayı verdi: `'queuebatch.BatchConfig' has invalid keys: flush_zaman`. Yapılandırmayı her değiştirdiğinizde önce doğrulayın, sonra Collector'ı yeniden başlatın.

## 8.5 Çalıştıralım

```bash
cd ornekler/bolum-08-collector
export CLICKSTACK_API_KEY=<Ingestion API key>
docker compose up -d
```

Ajanın açılış mesajlarının sonunda şunu görmelisiniz:

```bash
docker compose logs ajan | grep -E "Everything is ready|Started watching"
```

```text
ajan-1  | ... info  service@v0.167.0/service.go:258  Everything is ready. Begin running and processing data.
ajan-1  | ... info  fileconsumer/file.go:470  Started watching file  {..., "path": "/var/log/eski-uygulama/odeme.log"}
```

Sağlık kontrolü de hazır:

```bash
curl -s localhost:13133/
```

```text
{"status":"Server available","upSince":"2026-12-20T23:33:38.530596219Z","uptime":"8.018289873s"}
```

### Dosyadan gelen log'lar

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT Timestamp, SeverityText, Body, LogAttributes
  FROM otel_logs WHERE ServiceName = 'eski-odeme'
  ORDER BY Timestamp DESC LIMIT 6"
```

```text
   ┌─────────────────────Timestamp─┬─SeverityText─┬─Body──────────────────────────────────────────────────────────────────┬─LogAttributes───────────────────────────────────┐
1. │ 2026-12-20 23:39:08.000000000 │ info         │ Ödeme alındı siparis=S-5178 musteri=***@*** tutar=386.78              │ {'bilesen':'odeme','log.file.name':'odeme.log'} │
2. │ 2026-12-20 23:39:07.000000000 │ info         │ Ödeme alındı siparis=S-5177 musteri=***@*** tutar=349.77              │ {'bilesen':'odeme','log.file.name':'odeme.log'} │
3. │ 2026-12-20 23:39:06.000000000 │ info         │ Ödeme alındı siparis=S-5176 musteri=***@*** tutar=312.76              │ {'bilesen':'odeme','log.file.name':'odeme.log'} │
4. │ 2026-12-20 23:39:05.000000000 │ warn         │ Banka cevabı yavaş sure_ms=975                                        │ {'bilesen':'banka','log.file.name':'odeme.log'} │
5. │ 2026-12-20 23:39:04.000000000 │ error        │ Kart reddedildi kart=****-****-****-1174 musteri=***@*** tutar=238.74 │ {'bilesen':'odeme','log.file.name':'odeme.log'} │
6. │ 2026-12-20 23:39:03.000000000 │ info         │ Ödeme alındı siparis=S-5173 musteri=***@*** tutar=201.73              │ {'bilesen':'odeme','log.file.name':'odeme.log'} │
   └───────────────────────────────┴──────────────┴───────────────────────────────────────────────────────────────────────┴─────────────────────────────────────────────────┘
```

Her şey yerli yerinde:

- **Zaman damgaları** satırın kendisinden alınmış. Saniye hassasiyetinde, çünkü eski uygulama zamanı öyle yazıyor.
- **Seviyeler** doğru: `[ERROR]` → `error`, `[WARN]` → `warn`.
- **Kart numaraları ve e-postalar maskelenmiş**: `kart=****-****-****-1174`, `musteri=***@***`. Gerçek değerler hiçbir zaman ClickStack'e ulaşmadı.
- `bilesen` attribute olarak duruyor. `log.file.name`'i `file_log` alıcısı kendiliğinden ekledi.

Arayüzde `ServiceName:"eski-odeme"` araması yapıp bir satırı açtığınızda aynı bilgileri görürsünüz. Resource attribute'ları arasında ajanın eklediği `host.name` ve `os.type` da var:

![Eski uygulamanın ajan tarafından okunup maskelenmiş log'u](gorseller/bolum-08/01-eski-uygulama-loglari.png)

> **Dikkat:** Maskeleme kurallarınız ancak düzenli ifadeleriniz kadar iyidir. Bizim kart numarası kuralımız yalnızca `1111-2222-3333-4444` biçimini yakalar. Aynı numara boşluklarla ya da bitişik yazılırsa maskelenmez. Kişisel veriyi korumanın en sağlam yolu, onu en baştan log'a yazmamaktır. Collector'daki maskeleme, bunu gözden kaçırdığınız durumlar için bir güvenlik ağıdır.

### Sunucu metrikleri

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT TimeUnix, MetricName, Attributes['state'] AS durum, round(Value * 100, 1) AS yuzde
  FROM otel_metrics_gauge
  WHERE MetricName = 'system.memory.utilization' AND ResourceAttributes['host.name'] = 'kitapci-sunucu'
  ORDER BY TimeUnix DESC LIMIT 6"
```

```text
   ┌────────────TimeUnix─┬─MetricName────────────────┬─durum──────────────┬─yuzde─┐
1. │ 2026-12-20 23:39:03 │ system.memory.utilization │ buffered           │   0.9 │
2. │ 2026-12-20 23:39:03 │ system.memory.utilization │ cached             │  24.7 │
3. │ 2026-12-20 23:39:03 │ system.memory.utilization │ used               │   9.5 │
4. │ 2026-12-20 23:39:03 │ system.memory.utilization │ free               │  65.3 │
5. │ 2026-12-20 23:39:03 │ system.memory.utilization │ slab_unreclaimable │   0.7 │
6. │ 2026-12-20 23:39:03 │ system.memory.utilization │ slab_reclaimable   │   1.5 │
   └─────────────────────┴───────────────────────────┴────────────────────┴───────┘
```

Belleğin yüzde 9,5'i kullanımda, yüzde 24,7'si önbellekte, yüzde 65,3'ü boş. Bu sayılar test makinemize ait, sizinkiler farklı olacak. `host_metrics` toplam 15 farklı metrik üretti. Bunlar arasında `system.cpu.utilization`, `system.cpu.load_average.1m`, `system.filesystem.usage` ve `system.network.io` var. Bunları Bölüm 12'de bir dashboard'a dönüştüreceğiz.

### Uygulamalar ajana bağlanınca

`ajana-log-gonder.sh` betiği, Bölüm 3'tekine benzer bir log'u bu kez ajana gönderir. Bir farkla: İstekte `authorization` başlığı yok.

```bash
./ajana-log-gonder.sh
```

```text
Ajanın cevabı: HTTP 200
```

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT Timestamp, ServiceName, Body FROM otel_logs WHERE ServiceName = 'ajan-uzerinden'"
```

```text
   ┌─────────────────────Timestamp─┬─ServiceName────┬─Body───────────────────────────────────────────────────────────┐
1. │ 2026-12-20 23:39:01.000000000 │ ajan-uzerinden │ Bu log ajan üzerinden geldi, uygulama API anahtarını bilmiyor. │
   └───────────────────────────────┴────────────────┴────────────────────────────────────────────────────────────────┘
```

Bölüm 6 ve 7'deki uygulamaları da aynı şekilde ajana bağlayabilirdiniz. Yapmanız gereken tek şey `OTEL_EXPORTER_OTLP_ENDPOINT`'i `http://clickstack:4318` yerine `http://ajan:4318` yapmak ve `OTEL_EXPORTER_OTLP_HEADERS`'ı kaldırmak.

## 8.6 Kesinti deneyi: Ajan veriyi gerçekten koruyor mu?

Bir ajanın en önemli vaadi dayanıklılıktır. Bunu sınamak için `kesinti-deneyi.sh` betiğini yazdık. Betik şunları yapar:

1. ClickStack container'ını durdurur.
2. 15 saniye sonra, ClickStack hâlâ kapalıyken **ajanı da yeniden başlatır**. Ajanın bellekteki her şeyi kaybettiği bir an.
3. 10 saniye sonra ClickStack'i yeniden başlatır.
4. Kuyruğun boşalmasını bekler ve eski uygulamanın dosyasına yazdığı satır sayısıyla ClickHouse'a ulaşan kayıt sayısını karşılaştırır.

```bash
./kesinti-deneyi.sh
```

```text
23:40:15  ClickStack durduruldu
23:40:31  Ajan yeniden başlatıldı
23:40:41  ClickStack yeniden başlatıldı
Kuyruktaki verilerin gönderilmesi bekleniyor (45 sn)...
Aralık: 2026-12-20 23:39:54 - 2026-12-20 23:40:56 (UTC)
  Dosyadaki satır sayısı:       63
  ClickHouse'taki kayıt sayısı: 63 (benzersiz: 63)
```

Dosyaya yazılan 63 satırın 63'ü de ClickHouse'a ulaştı. ClickStack bu sürenin yaklaşık 25 saniyesinde kapalıydı. Ajan bu sırada ClickStack'e ulaşamadığını log'larına yazdı ve beklemeye geçti:

```text
info  internal/retry_sender.go:138  Exporting failed. Will retry the request after interval.
```

Ajan kesintinin ortasında yeniden başladığı hâlde hiçbir şey kaybolmadı ve hiçbir satır iki kez yazılmadı. Bunu sağlayan iki ayar var. İkisini de deneme yanılmayla öğrendik.

**Birinci ayar: Kalıcı kuyruk.** `sending_queue` varsayılan olarak bellekte tutulur. Ajan yeniden başladığında bellekteki kuyruk, yani gönderilmeyi bekleyen her şey kaybolur. `storage: file_storage` satırı kuyruğu diske taşır. `file_storage` eklentisi de bu diskin yerini (`/var/lib/otelcol/kuyruk`) belirler. O dizin de `kuyruk` adlı bir Docker volume'unda duruyor, yani container silinse bile kalıyor.

**İkinci ayar: Dosya konumunu hatırlamak.** Deneyin ilk sürümünde `file_log` alıcısına `storage` satırını eklememiştik. Sonuç şaşırtıcıydı: ClickHouse'ta dosyadakinden **fazla** kayıt vardı. Aynı aralıkta dosyada 57, ClickHouse'ta 83 satır. Ajan yeniden başladığında dosyanın neresinde kaldığını hatırlamadı ve `start_at: beginning` ayarı yüzünden dosyayı **baştan** okudu. Daha önce gönderdiği her satırı bir kez daha gönderdi. Geliştirme sırasında ajanı birkaç kez yeniden başlattığımız için, bir noktada tabloda 523 benzersiz satırın toplam 1486 kopyası birikmişti. `file_log` alıcısına `storage: file_storage` eklediğimizde, okuma konumu da diske yazılmaya başladı ve tekrarlar bitti.

> **Dikkat:** `file_log` alıcısında `start_at: beginning` kullanıyorsanız `storage` ayarı **zorunludur**. Yoksa ajanın her yeniden başlaması, dosyalardaki bütün log'ların yeniden gönderilmesi demektir. Bu hata sessizdir: Ajan hiçbir uyarı vermez, yalnızca verileriniz çoğalır.

### Kuyruğun koruyamadığı an

Deneyi farklı ayarlarla beş kez çalıştırdık. ClickStack kapalıyken üretilen satırlar her seferinde teslim edildi. Ancak iki denemede başka bir şey oldu: ClickStack'in tamamen durmasından **hemen önceki** yaklaşık beş saniyelik veri (her seferinde 6 satır) kayboldu.

İzini sürünce sebep ortaya çıktı. ClickStack container'ını durdurmanın ne kadar sürdüğünü ölçtük:

```bash
time docker stop clickstack
docker inspect clickstack -f '{{.State.ExitCode}}'
```

`docker stop` her seferinde yaklaşık **10 saniye** sürdü ve container **137** çıkış koduyla kapandı. 137, sürecin `SIGKILL` sinyaliyle zorla öldürüldüğü anlamına gelir. `docker stop` önce container'a "kapan" diyen `SIGTERM` sinyalini gönderir, 10 saniye bekler, container hâlâ çalışıyorsa onu zorla öldürür. ClickStack all-in-one container'ında ilk süreç (PID 1) bir kabuk betiği (`/etc/local/entry.sh`) ve bu betik `SIGTERM`'i yakalayıp içerideki ClickHouse'a, Collector'a ve arayüze iletmiyor. Sonuç olarak hiçbiri düzgün kapanma fırsatı bulamıyor.

Kaybolan veri tam olarak bu ana denk geliyor. ClickStack'in Collector'ı veriyi ClickHouse'a yazmadan önce bellekte **5 saniyeye kadar** biriktirir (8.8'de bu ayarı göreceğiz). Ajan son paketini gönderdi ve `200 OK` cevabını aldı. Ajan açısından iş bitmişti. Ama o paket ClickStack Collector'ının belleğinde beklerken container zorla öldürüldü. İki denemede de kaybolan satırlar, `SIGKILL`'den önceki 5-6 saniyeye aitti. Ajanın paketi `SIGKILL`'den sonra gönderdiği denemelerde ise gönderim başarısız oldu, ajan paketi kuyrukta tuttu ve hiçbir şey kaybolmadı.

Buradan çıkan ders genel bir ilkedir: **Bir kuyruk, yalnızca kendi tuttuğu veriyi korur.** Ajanın kuyruğu, ClickStack'e ulaşılamayan durumlara karşı koruma sağlar. ClickStack'in veriyi kabul edip kendi içinde kaybetmesine karşı ise koruma sağlayamaz. All-in-one imajını üretim ortamında kullanmanın neden önerilmediğini ve ClickStack'i daha güvenli çalıştırmanın yollarını Bölüm 15, 17 ve 19'da konuşacağız.

## 8.7 Alternatif: ClickStack'in Collector'ını genişletmek

Ajan kurmak her zaman gerekli değildir. ClickStack'in kendi Collector'ı da ek alıcılarla genişletilebilir. ClickStack belgelerindeki entegrasyon örnekleri (Nginx, PostgreSQL, Redis log'ları gibi) genellikle bu yolu kullanır:

1. Ek alıcıları ve pipeline'ları içeren bir YAML dosyası yazılır.
2. Bu dosya ClickStack container'ına bağlanır ve `CUSTOM_OTELCOL_CONFIG_FILE` ortam değişkeniyle yolu bildirilir.
3. Okunacak log dosyaları da ClickStack container'ına bağlanır.

ClickStack bu dosyayı kendi temel yapılandırmasıyla birleştirir. Bunu all-in-one imajında da doğruladık: İmajın içindeki Collector yöneticisinin şablonunda (`/etc/otel/supervisor.yaml.tmpl`), bu değişken ayarlıysa dosyayı yapılandırma listesine ekleyen bir satır var.

Hangisini seçmeli?

| | Ajan | ClickStack Collector'ını genişletmek |
|---|---|---|
| Kurulum | Ayrı bir container | Ek container yok |
| Log dosyalarına erişim | Ajan, dosyaların olduğu makinede çalışır | Dosyalar ClickStack container'ına bağlanmalı. Pratikte ClickStack ile aynı makinede olmalılar. |
| ClickStack'i yeniden başlatmak | Gerekmez | Her yapılandırma değişikliğinde gerekir |
| Dayanıklılık | ClickStack kapalıyken veri ajanda bekler | Ek koruma yok |
| Uygun olduğu durum | Birden fazla sunucu, üretim ortamları | Tek makinede deneme, ClickStack'le aynı makinedeki servisler |

Bu kitapta ajan yolunu tercih ediyoruz. Bölüm 9'da Kitapçı uygulaması için kuracağımız ajana Nginx, PostgreSQL ve Redis için alıcılar ekleyeceğiz.

## 8.8 Perde arkası: ClickStack'in kendi Collector'ı

Şimdiye kadar birkaç davranışı gözlemledik ama açıklamadık. Bölüm 3'te verilerin birkaç saniye gecikmeyle göründüğünü ve seviye metninin küçük harfe çevrildiğini gördük. Bölüm 4'te ise yalnızca sayısal seviye gönderildiğinde metnin kendiliğinden doldurulduğunu gördük. Bunların hepsi ClickStack'in Collector'ındaki işlemcilerden geliyor. Temel yapılandırmayı container'ın içinde okuyabilirsiniz:

```bash
docker exec clickstack cat /etc/otelcol-contrib/config.yaml
```

Dosyanın en ilginç kısımları:

- **`transform` işlemcisi**, log'lar için bir dizi OTTL kuralı çalıştırır:
  - Log gövdesi JSON içeriyorsa onu ayrıştırır ve alanlarını log attribute'larına ekler.
  - Log'un seviyesi hiç belirtilmemişse, önce JSON'dan gelen `level`, `severity` ya da `log.level` gibi alanlara bakar. Bulamazsa gövdenin ilk 256 karakterinde `error`, `warn`, `debug` gibi bir kelime arar. Hiçbirini bulamazsa seviyeyi `info` kabul eder.
  - Yalnızca sayısal seviye geldiyse metni sayıdan türetir (Bölüm 4'te gördüğümüz davranış).
  - Son olarak seviye metnini **küçük harfe çevirir**.
- **`batch` işlemcisi** veriyi 10.000 kayıt birikene kadar ya da en fazla **5 saniye** bekletir. Yorum satırında sebebi yazıyor: ClickHouse az sayıda büyük INSERT'i sever. Collector'ın kendi varsayılanları (200 milisaniye) düşük trafikte çok küçük paketler oluşturur ve tablolarda gereğinden fazla parça birikmesine yol açar. Bu değerler `HYPERDX_OTEL_BATCH_SEND_BATCH_SIZE` ve `HYPERDX_OTEL_BATCH_TIMEOUT` ortam değişkenleriyle değiştirilebilir. Verilerin arayüze birkaç saniye gecikmeyle düşmesinin sebebi bu.
- **`memory_limiter`** Collector'ın belleğini 1500 MiB ile sınırlar.
- **`health_check`** eklentisi 13133 portunda, Collector'ın kendi metrikleri ise 8888 portunda yayınlanır.

Alıcılar ve ClickHouse göndericisi bu dosyada yok. Dosyadaki yorumlar, onların ClickStack'in arayüz sunucusu tarafından OpAMP üzerinden dinamik olarak eklendiğini söylüyor. Bölüm 2'de bahsettiğimiz `effective.yaml`, bu iki parçanın birleşmiş hâlidir.

> **Not:** Seviye tahmini yanılabilir. Seviyesi belirtilmemiş iki log gönderdik. Gövdesi "Tarama bitti: 0 error found" olan log `error` (17) olarak, "Sipariş tamamlandı" olan ise `info` (9) olarak kaydedildi. İlki aslında iyi bir haber, ama içinde "error" kelimesi geçtiği için hata sayıldı. Bu yüzden uygulamalarınızda log seviyesini her zaman açıkça belirtin. Bizim ajanımız seviyeyi `severity` ayarıyla satırın kendisinden aldığı için tahmin devreye girmedi.

## Temizlik

```bash
docker compose down
```

Bu komut container'ları siler ama `loglar` ve `kuyruk` volume'larını korur. Onları da silmek için `docker compose down -v` kullanın. Bölüm 9'da Kitapçı uygulamasına kendi ajanını, aynı yapılandırma ilkeleriyle kuracağız.

## Özet

- **Ajan** rolündeki bir Collector, verinin kaynağına yakın çalışır: Uygulamaların verisini alır, log dosyalarını okur, sunucu metriklerini toplar ve hepsini **ağ geçidi** rolündeki ClickStack Collector'ına iletir. Ajan için standart **contrib** dağıtımı önerilir.
- Collector yapılandırması **receivers**, **processors**, **exporters**, **extensions** ve bunları birbirine bağlayan **pipeline**'lardan oluşur. Bir bileşen ancak bir pipeline'da kullanılınca çalışır. `memory_limiter` ilk işlemci olmalıdır.
- `file_log` alıcısı ve `regex_parser` operatörü düz metin log'ları alanlarına ayırır. **Zaman damgasını ve seviyeyi** satırın kendisinden almayı unutmayın.
- `transform` işlemcisi ve OTTL ile kişisel veriler ClickStack'e ulaşmadan **maskelenebilir**.
- Collector 0.167'de bileşen adları değişti (`file_log`, `host_metrics`, `otlp_http`, `resource_detection`) ve `batch` işlemcisi kullanımdan kalktı. Toplu gönderim göndericinin `sending_queue.batch` ayarıyla yapılır. Yapılandırmayı `validate` komutuyla doğrulayın.
- **`sending_queue.storage`** kuyruğu diskte tutar. **`file_log` alıcısının `storage` ayarı**, ajan yeniden başladığında log'ların tekrar tekrar gönderilmesini önler.
- Kesinti deneyimizde ClickStack kapalıyken üretilen bütün veri teslim edildi. Ancak all-in-one container'ı `SIGTERM`'i işlemediği için `docker stop` onu 10 saniye sonra zorla öldürür. ClickStack'in kabul edip henüz yazmadığı birkaç saniyelik veri bu anda kaybolabilir. Bir kuyruk yalnızca kendi tuttuğu veriyi korur.
- ClickStack'in Collector'ı log'larda JSON ayrıştırma, seviye tahmini ve küçük harfe çevirme yapar. Veriyi 5 saniyeye kadar biriktirerek yazar.

## Kendinizi sınayın

1. Ajan rolündeki bir Collector, uygulamaların doğrudan ClickStack'e bağlanmasına göre hangi dört kazancı sağlar?
2. `file_log` alıcısında `timestamp` ayarını atlarsanız log'ların zaman damgası ne olur? Bu neden sorun yaratır?
3. `processors: [resource/eski, memory_limiter, transform/maskele]` sıralamasındaki sorun nedir?
4. Ajanınızı her yeniden başlattığınızda ClickStack'teki log sayısının aniden arttığını fark ettiniz. Neyi kontrol edersiniz?
5. Ajanın kalıcı kuyruğu, ClickStack container'ı durdurulduğunda veri kaybını tamamen önler mi? Neden?
