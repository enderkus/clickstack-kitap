# Bölüm 9 — Altyapıyı İzlemek: Nginx, PostgreSQL ve Redis

Bir uygulama yalnızca sizin yazdığınız koddan oluşmaz. İstekler önce bir web sunucusundan geçer, veriler bir veritabanında durur, sık kullanılan bilgiler bir önbellekte bekler. Bu bileşenlerin koduna OpenTelemetry SDK'sı ekleyemezsiniz, ama onlar da konuşur. Log dosyaları yazar ve kendi istatistiklerini sorgulanabilir biçimde tutarlar. Bir yavaşlığın sebebi çoğu zaman tam da bu bileşenlerdedir.

Bu bölümde Kitapçı uygulamasının önüne bir **Nginx**, yanına bir **Redis** koyacak ve Bölüm 8'de öğrendiğimiz ajanla Nginx'in, PostgreSQL'in ve Redis'in log'larını ve metriklerini toplayacağız. Ardından ClickStack belgelerindeki hazır dashboard'ları içe aktaracak ve onları kendi verimizle sınayacağız. Bu sınav, bölümün en öğretici kısmı olacak.

**Bu bölümde:**

- Nginx erişim log'larını JSON olarak yazmayı ve ajanla okumayı,
- PostgreSQL log'larını CSV olarak toplamayı ve yavaş sorguları yakalamayı,
- Gereksiz log'ları ajanda atmayı (`filter` işlemcisi),
- PostgreSQL ve Redis metriklerini toplamayı,
- Hazır dashboard'ları içe aktarmayı ve doğrulamayı,
- ClickStack'in "sum" türündeki metrikleri nasıl çizdiğini öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-09-entegrasyonlar/`

| Dosya | Ne yapar? |
|---|---|
| `docker-compose.yml` | Kitapçı'yı Nginx, Redis ve ajanla birlikte başlatır |
| `nginx/nginx.conf` | Nginx yapılandırması: web servisine yönlendirme ve JSON erişim log'u |
| `postgres/izleme-kullanicisi.sql` | Yalnızca izleme yetkisi olan bir veritabanı kullanıcısı oluşturur |
| `ajan/config.yaml` | Ajanın yapılandırması |
| `trafik.sh` | Nginx üzerinden istek gönderir, Redis'e yük bindirir |
| `pano-indir.sh` | Belgelerdeki hazır dashboard'ları indirir ve düzeltilmiş kopyalarını üretir |

## 9.1 Mimari

```mermaid
flowchart LR
    K((Kullanıcı)) -->|:8088| N[Nginx]
    N --> W[web<br/>Node.js]
    W --> C[katalog<br/>Python]
    C --> P[(PostgreSQL)]
    R[(Redis)]
    subgraph Ajan[ajan Collector]
        direction TB
        A1[OTLP alıcısı]
        A2[Nginx log'ları]
        A3[PostgreSQL log'ları<br/>ve metrikleri]
        A4[Redis metrikleri]
    end
    W -. OTLP .-> A1
    C -. OTLP .-> A1
    N -. erisim.log .-> A2
    P -. CSV log + istatistik .-> A3
    R -. INFO .-> A4
    Ajan -->|API anahtarıyla| CS[ClickStack]
```

Bölüm 7'deki uygulamadan iki fark var:

1. Kullanıcılar artık uygulamaya doğrudan değil, **Nginx** üzerinden (`localhost:8088`) erişiyor.
2. `web` ve `katalog` telemetrilerini ClickStack'e değil **ajana** gönderiyor. `docker-compose.yml`'de uç nokta `http://ajan:4318` oldu ve `OTEL_EXPORTER_OTLP_HEADERS` satırı kalktı. API anahtarını yalnızca ajan biliyor.

Redis'i uygulamamız henüz kullanmıyor. Onu, izlemeyi öğrenmek için ekledik ve `trafik.sh` içinde Redis'in kendi yük testi aracı `redis-benchmark` ile çalıştıracağız.

## 9.2 Çalıştıralım

Önce Bölüm 7'deki uygulamayı durdurun:

```bash
cd ornekler/bolum-07-nodejs
docker compose down
```

Bu adımın bir sebebi var. PostgreSQL imajı, `/docker-entrypoint-initdb.d/` klasöründeki SQL dosyalarını **yalnızca veritabanı ilk kez oluşturulurken** çalıştırır. Bu bölümde oraya, izleme kullanıcısını oluşturan yeni bir dosya ekledik. Eski veritabanı yerinde kalırsa bu dosya hiç çalışmaz. Biz de ilk denememizde bunu yaşadık. PostgreSQL log'unda şu satırı görüp izleme kullanıcısının neden oluşmadığını anladık:

```text
PostgreSQL Database directory appears to contain a database; Skipping initialization
```

Şimdi bu bölümün yığınını başlatın:

```bash
cd ../bolum-09-entegrasyonlar
export CLICKSTACK_API_KEY=<Ingestion API key>
docker compose up -d --build
./trafik.sh
```

```text
100 istek Nginx üzerinden gönderildi.
SET: 235294.11 requests per second, p50=0.023 msec
GET: 270270.28 requests per second, p50=0.023 msec
```

`trafik.sh` Nginx üzerinden 100 istek gönderir. Bunların 20'si bilerek 404 alır (`/kitap/99` ve `/olmayan-sayfa`), 10'u yavaş `/rapor` sayfasına, 10'u satın alma isteğidir. Ardından Redis'e 20.000 SET ve 20.000 GET komutu gönderir. Redis'in saniyedeki istek sayıları sizin makinenizde farklı olacak.

> **Not:** Veritabanı ilk kez oluşturulurken ajanın log'larında bir kez `connection refused` hatası görebilirsiniz. PostgreSQL ilk kurulumu sırasında ağ bağlantılarını kabul etmez. Ajan 10 saniye sonra yeniden dener ve bağlanır.

## 9.3 Nginx erişim log'ları

Nginx her isteği bir satırla **erişim log'una** (access log) yazar. Varsayılan biçim insan için okunaklıdır ama bir makinenin ayrıştırması zordur. Bu yüzden `nginx/nginx.conf`'ta ClickStack belgelerindeki JSON biçimini kullandık:

```nginx
  log_format json_combined escape=json
    '{'
      '"time_local":"$time_local",'
      '"remote_addr":"$remote_addr",'
      '"request_method":"$request_method",'
      '"request_uri":"$request_uri",'
      '"status":$status,'
      '"body_bytes_sent":$body_bytes_sent,'
      '"request_time":$request_time,'
      '"upstream_response_time":"$upstream_response_time",'
      '"http_referer":"$http_referer",'
      '"http_user_agent":"$http_user_agent"'
    '}';
  access_log /var/log/nginx/erisim.log json_combined;
```

`request_time`, Nginx'in isteği karşılaması için geçen toplam süredir (saniye). `upstream_response_time` ise arkadaki servisin (bizim için `web`) cevap verme süresidir. İkisi arasındaki fark, Nginx'in kendi harcadığı zamandır.

> **Dikkat:** Log dosyasının adı neden `access.log` değil de `erisim.log`? Resmî Nginx imajında `/var/log/nginx/access.log` gerçek bir dosya değil, `/dev/stdout`'a giden bir **kısayoldur** (symlink). İmaj, log'ların `docker logs` ile görünmesi için böyle hazırlanmış. Biz `/var/log/nginx` klasörüne bir Docker volume'u bağladığımızda, Docker volume'u imajdaki içerikle doldurdu ve kısayollar da volume'a kopyalandı:
>
> ```text
> lrwxrwxrwx    1 root     root            11 Dec  9 21:15 access.log -> /dev/stdout
> lrwxrwxrwx    1 root     root            11 Dec  9 21:15 error.log -> /dev/stderr
> ```
>
> Sonuç: Nginx log'larını hâlâ ekrana yazıyordu, ajan da dosyadan hiçbir şey okuyamıyordu. Hata mesajı da yoktu. Farklı bir dosya adı kullanmak sorunu çözdü.

Ajan bu dosyayı `json_parser` operatörüyle okur:

```yaml
  file_log/nginx:
    include: [/var/log/nginx/erisim.log]
    start_at: beginning
    storage: file_storage
    operators:
      - type: json_parser
        parse_from: body
        parse_to: attributes
        timestamp:
          parse_from: attributes.time_local
          layout: '%d/%b/%Y:%H:%M:%S %z'
        severity:
          parse_from: attributes.status
          overwrite_text: true   # seviye metni "200" değil "INFO" olsun
          mapping:
            info: [2xx, 3xx]
            warn: 4xx
            error: 5xx
```

- `json_parser`, satırdaki her JSON alanını bir log attribute'u yapar.
- `timestamp` bölümünün `layout`'u bu kez Go biçiminde değil, `strptime` biçiminde (`%d/%b/%Y...`): `20/Dec/2026:23:53:27 +0000`. `layout_type` belirtilmediğinde varsayılan budur.
- `severity` bölümü, HTTP durum kodunu log seviyesine çevirir. `2xx`, `4xx` gibi değerler, o aralıktaki bütün kodlar anlamına gelir. Böylece 404'ler `warn`, 500'ler `error` olur.
- `overwrite_text: true` satırını deneyerek ekledik. Onsuz seviye **numarası** doğru ayarlanıyordu, ama seviye **metni** olarak durum kodunun kendisi yazılıyordu: `SeverityText` sütununda `info` yerine `200`, `warn` yerine `404` vardı. Bu ayar, metni numaraya karşılık gelen standart adla değiştirir.

Sonuca bakalım:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT LogAttributes['status'] AS durum, SeverityText AS seviye, count() AS istek
  FROM otel_logs WHERE ServiceName = 'nginx'
  GROUP BY durum, seviye ORDER BY durum"
```

```text
   ┌─durum─┬─seviye─┬─istek─┐
1. │ 200   │ info   │    80 │
2. │ 404   │ warn   │    20 │
   └───────┴────────┴───────┘
```

100 isteğin 80'i başarılı, 20'si 404. Hangi sayfaların yavaş olduğunu da Nginx'in gözünden görebiliriz:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT LogAttributes['request_uri'] AS yol, count() AS istek,
         round(quantile(0.95)(toFloat64OrZero(LogAttributes['request_time'])) * 1000) AS p95_ms
  FROM otel_logs WHERE ServiceName = 'nginx'
  GROUP BY yol ORDER BY p95_ms DESC LIMIT 5"
```

```text
   ┌─yol─────────────┬─istek─┬─p95_ms─┐
1. │ /rapor          │    10 │   1223 │
2. │ /sepet/2?adet=1 │     5 │     20 │
3. │ /sepet/4?adet=1 │     5 │     20 │
4. │ /               │    30 │     13 │
5. │ /kitap/2        │    10 │     10 │
   └─────────────────┴───────┴────────┘
```

`/rapor` sayfası açık ara en yavaşı. Log attribute'ları `Map(String, String)` sütununda **metin** olarak saklandığı için süreyi `toFloat64OrZero` ile sayıya çevirdik. Bölüm 5'teki ödeme tutarlarında da aynısını yapmıştık. Sayılar sizin çalıştırmanızda biraz farklı olacak, ama sıralama aynı kalacaktır.

Arayüzde `ServiceName:"nginx"` araması yapıp 404 alan bir isteği açtığınızda, JSON'dan çıkan bütün alanları log attribute'ları arasında görürsünüz:

![Nginx'in 404 alan bir isteğinin log kaydı](gorseller/bolum-09/01-nginx-loglari.png)

## 9.4 PostgreSQL log'ları

PostgreSQL log'larını varsayılan olarak ekrana (stderr) yazar. Onları bir dosyaya, ayrıştırması kolay bir biçimde yazdırmak için birkaç ayar gerekir. `docker-compose.yml`'de bu ayarları PostgreSQL'in başlatma komutuna `-c` parametreleriyle verdik:

```yaml
    command:
      - postgres
      - -c
      - logging_collector=on
      - -c
      - log_destination=csvlog
      - -c
      - log_directory=/var/log/postgresql
      - -c
      - log_file_mode=0644
      - -c
      - log_min_duration_statement=200
      - -c
      - log_connections=on
```

| Ayar | Anlamı |
|---|---|
| `logging_collector=on` | Log'ları dosyaya yazan arka plan sürecini başlatır |
| `log_destination=csvlog` | Log'ları CSV biçiminde yazar. Her satır, sütunları belli bir kayıttır. |
| `log_directory` | Log dosyalarının klasörü (ajanla paylaşılan volume) |
| `log_file_mode=0644` | Dosyaları başka kullanıcıların da okuyabileceği izinlerle oluşturur |
| `log_min_duration_statement=200` | 200 milisaniyeden uzun süren her sorguyu log'a yazar |
| `log_connections=on` | Her yeni bağlantıyı log'a yazar |

Bir ayrıntı daha var: Log klasörü bir Docker volume'u olduğu için sahibi `root` oluyor ve PostgreSQL oraya yazamıyor. İlk denememizde PostgreSQL şu hatayla açılmayı reddetti:

```text
FATAL:  could not open log file "/var/log/postgresql/postgresql-2026-12-20_234923.log": Permission denied
```

Bu yüzden imajın başlatma betiğinin önüne, klasörün sahibini değiştiren küçük bir komut ekledik:

```yaml
    entrypoint: ["sh", "-c", "chown postgres:postgres /var/log/postgresql && exec docker-entrypoint.sh \"$$@\"", "--"]
```

Ajan tarafında, ClickStack belgelerindeki `csv_parser` yapılandırmasını kullandık. Başlık satırı, PostgreSQL 17'nin CSV log'undaki 26 sütunun adlarını sırayla verir:

```yaml
  file_log/postgres:
    include: [/var/log/postgresql/*.csv]
    start_at: beginning
    storage: file_storage
    # Çok satırlı sorgular tek bir kayıt olsun: her kayıt bir tarihle başlar
    multiline:
      line_start_pattern: '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}'
    operators:
      - type: csv_parser
        parse_from: body
        parse_to: attributes
        header: 'log_time,user_name,database_name,process_id,connection_from,session_id,session_line_num,command_tag,session_start_time,virtual_transaction_id,transaction_id,error_severity,sql_state_code,message,detail,hint,internal_query,internal_query_pos,context,query,query_pos,location,application_name,backend_type,leader_pid,query_id'
        lazy_quotes: true
        timestamp:
          parse_from: attributes.log_time
          layout: '%Y-%m-%d %H:%M:%S.%L %Z'
        severity:
          parse_from: attributes.error_severity
          overwrite_text: true
          mapping:
            debug: [DEBUG1, DEBUG2, DEBUG3, DEBUG4, DEBUG5]
            info: [LOG, INFO, NOTICE]
            warn: WARNING
            error: ERROR
            fatal: [FATAL, PANIC]
      - type: move
        from: attributes.message
        to: body
```

- `multiline` bölümü önemlidir. Birden fazla satıra yayılan bir SQL sorgusu CSV dosyasında da birden fazla satır kaplar. Bu ayar, "yeni kayıt bir tarihle başlar, tarihle başlamayan satırlar öncekinin devamıdır" der.
- PostgreSQL'in seviyeleri OpenTelemetry'ninkilerden farklıdır. En yaygını `LOG`'dur. `mapping` bölümü onları eşleştirir.
- Son olarak PostgreSQL'in mesajını log gövdesine taşıdık.

### Yavaş sorgular

`log_min_duration_statement=200` ayarı sayesinde 200 milisaniyeyi aşan her sorgu log'a düştü:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT Timestamp, LogAttributes['database_name'] AS vt, Body
  FROM otel_logs WHERE ServiceName = 'postgresql' AND Body LIKE 'duration:%'
  ORDER BY Timestamp LIMIT 3"
```

```text
   ┌─────────────────────Timestamp─┬─vt──────┬─Body─────────────────────────────────────────────────────────┐
1. │ 2026-12-21 00:03:39.673000000 │ kitapci │ duration: 873.942 ms  execute <unnamed>: SELECT pg_sleep($1) │
2. │ 2026-12-21 00:03:40.717000000 │ kitapci │ duration: 904.929 ms  execute <unnamed>: SELECT pg_sleep($1) │
3. │ 2026-12-21 00:03:41.659000000 │ kitapci │ duration: 809.881 ms  execute <unnamed>: SELECT pg_sleep($1) │
   └───────────────────────────────┴─────────┴──────────────────────────────────────────────────────────────┘
```

Toplam 10 yavaş sorgu var, `/rapor` isteği sayısı kadar. Bölüm 6'da katalog servisinin `/yavas` uç noktasına bilerek koyduğumuz `pg_sleep` çağrısını, bu kez veritabanının kendi gözünden yakaladık. Trace'ler bize "veritabanı çağrısı uzun sürdü" diyordu. PostgreSQL log'u ise hangi sorgunun, tam olarak kaç milisaniye sürdüğünü söylüyor.

### Gürültüyü kaynağında atmak

İlk denememizde PostgreSQL log'larının sayısı bizi şaşırttı: Birkaç dakikada binden fazla kayıt. Mesajlara göre gruplayınca sebep ortaya çıktı. Kayıtların büyük kısmı şu üç satırın tekrarıydı:

```text
connection received: host=[local]
connection authenticated: user="kitapci" method=trust (/var/lib/postgresql/data/pg_hba.conf:117)
connection authorized: user=kitapci database=kitapci application_name=pg_isready
```

Bunlar `docker-compose.yml`'deki **sağlık kontrolünden** geliyor. Docker her 2 saniyede bir `pg_isready` komutunu çalıştırıyor, `log_connections=on` ayarı da her bağlantıyı log'a yazıyor. Her kontrol 3 satır, yani dakikada 90, günde yaklaşık 130 bin satır. Hepsi işe yaramaz.

Bu satırları ClickStack'e göndermeden atmak için ajana bir `filter` işlemcisi ekledik:

```yaml
  # Docker'ın sağlık kontrolü (pg_isready) her 2 saniyede bir yerel soketten bağlanıyor ve
  # her seferinde log üretiyor. Bu gürültüyü ClickStack'e göndermeden at.
  filter/saglik-kontrolu:
    error_mode: ignore
    logs:
      log_record:
        - 'attributes["connection_from"] == "[local]"'
```

`filter` işlemcisi, koşulu sağlayan kayıtları **atar**. Koşulu OTTL ile yazdık: CSV'deki `connection_from` sütunu `[local]` ise, yani bağlantı ağdan değil container'ın içindeki yerel soketten geliyorsa. Uygulamamız ve ajan PostgreSQL'e ağ üzerinden bağlandığı için yerel soketi yalnızca sağlık kontrolü kullanıyor.

Ölçtüğümüz anda PostgreSQL'in log dosyasında 761 kayıt vardı. Bunların 354'ü yerel soketten geliyordu ve ClickHouse'a tam olarak geriye kalan 407 kayıt ulaşmıştı. Kayıtların yarıya yakını, tek bir satır yapılandırmayla, hiç depolanmadan elendi.

> **İpucu:** Gözlemlenebilirlik verisinin maliyeti büyük ölçüde hacmiyle belirlenir. Bir log satırının değeri yoksa onu ClickHouse'a yazıp sonra silmek yerine, ajanda hiç göndermemek en ucuz yoldur. Bölüm 16'da veri hacmi ve saklama maliyetine ayrıca döneceğiz.

### Log'ların anlattığı bir hikâye

Filtreden sonra kalan log'larda başka bir şey dikkatimizi çekti:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT substring(Body, 1, 60) AS mesaj, count() AS adet
  FROM otel_logs WHERE ServiceName = 'postgresql'
  GROUP BY mesaj ORDER BY adet DESC LIMIT 4"
```

```text
   ┌─mesaj────────────────────────────────────────────────────────┬─adet─┐
1. │ connection authenticated: identity="kitapci" method=scram-sh │  100 │
2. │ connection authorized: user=kitapci database=kitapci         │  100 │
3. │ connection authenticated: identity="otel_izleme" method=scra │   23 │
4. │ connection authorized: user=otel_izleme database=postgres    │   22 │
   └──────────────────────────────────────────────────────────────┴──────┘
```

Katalog servisi tam 100 kez bağlantı açmış. Trace'lere baktığımızda katalog servisinin de tam 100 istek karşıladığını gördük. Yani katalog **her istekte yeni bir veritabanı bağlantısı** açıyor. Kodu açınca bunu doğruladık: Bölüm 6'da yazdığımız `sorgu()` fonksiyonu her çağrıda `psycopg.connect()` çağırıyor. Bağlantı kurmak, özellikle parola doğrulamasıyla birlikte, her istekte birkaç milisaniyelik gereksiz bir maliyet demek. Gerçek bir uygulamada bunun çözümü bir **bağlantı havuzu** (connection pool) kullanmaktır.

Bu, gözlemlenebilirliğin küçük ama tipik bir kazancı: Hiç aramadığımız bir iyileştirme fırsatını, başka bir amaçla topladığımız veri gösterdi.

## 9.5 PostgreSQL metrikleri

Log'lar olayları anlatır. Veritabanının genel durumunu (kaç bağlantı var, saniyede kaç işlem yapılıyor, tablolar ne kadar büyük) ise **metrikler** söyler. PostgreSQL bu bilgileri `pg_stat_database` gibi istatistik görünümlerinde tutar. Collector'ın `postgresql` alıcısı bu görünümleri düzenli olarak sorgular.

Alıcının bir veritabanı kullanıcısına ihtiyacı var. Uygulamanın kullanıcısını vermek yerine, yalnızca istatistikleri okuyabilen ayrı bir kullanıcı oluşturduk:

```sql
-- Collector'ın PostgreSQL istatistiklerini okuyabilmesi için yalnızca izleme yetkisi olan bir kullanıcı.
CREATE USER otel_izleme WITH PASSWORD 'otel_izleme';
GRANT pg_monitor TO otel_izleme;
```

`pg_monitor`, PostgreSQL'in izleme araçları için hazırladığı yerleşik bir roldür. Tablolardaki veriyi okuyamaz, yalnızca istatistikleri görür.

```yaml
  postgresql:
    endpoint: postgres:5432
    transport: tcp
    username: otel_izleme
    password: ${env:POSTGRES_IZLEME_PAROLASI}
    databases: [kitapci]
    collection_interval: 10s
    tls:
      insecure: true
```

`tls: insecure: true`, şifresiz bağlantıya izin verir. Geliştirme ortamı için uygundur. Üretimde PostgreSQL'iniz TLS kullanıyorsa bu satırı kaldırıp sertifikaları yapılandırmalısınız.

Alıcı 17 farklı metrik üretti. Bazıları:

| Metrik | Anlamı |
|---|---|
| `postgresql.backends` | Açık bağlantı sayısı |
| `postgresql.commits`, `postgresql.rollbacks` | Tamamlanan ve geri alınan işlem sayıları |
| `postgresql.db_size` | Veritabanının diskteki boyutu |
| `postgresql.blocks_read` | Diskten (önbellek dışından) okunan blok sayısı |
| `postgresql.operations` | Tablolardaki ekleme, güncelleme ve silme sayıları |
| `postgresql.table.size`, `postgresql.index.size` | Tablo ve indeks boyutları |

> **Not:** Ajan açılırken şu uyarıyı yazar: `Feature gate receiver.postgresql.separateSchemaAttr is not enabled`. Bu uyarı, tablo metriklerinde şema adının ileride ayrı bir attribute olarak verileceğini haber veriyor. Şimdilik bir şey yapmanız gerekmiyor.

## 9.6 Redis metrikleri

Redis alıcısı en basit olanı. Redis'e bağlanır ve `INFO` komutunun çıktısını metriklere çevirir:

```yaml
  redis:
    endpoint: redis:6379
    collection_interval: 10s
```

`trafik.sh`'nin çalıştırdığı yük testinden sonra:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT MetricName, argMax(Value, TimeUnix) AS son_deger
  FROM otel_metrics_sum
  WHERE ServiceName = 'redis'
    AND MetricName IN ('redis.commands.processed', 'redis.keyspace.hits', 'redis.keyspace.misses', 'redis.connections.received')
  GROUP BY MetricName ORDER BY MetricName"
```

```text
   ┌─MetricName─────────────────┬─son_deger─┐
1. │ redis.commands.processed   │     40019 │
2. │ redis.connections.received │        22 │
3. │ redis.keyspace.hits        │     20000 │
4. │ redis.keyspace.misses      │         0 │
   └────────────────────────────┴───────────┘
```

20.000 SET ve 20.000 GET komutu, artı ajanın kendi `INFO` sorguları gibi birkaç yönetim komutu. GET komutlarının hepsi aradığı anahtarı bulmuş (`keyspace.hits`). Gerçek bir önbellekte `hits` ile `misses` arasındaki oran, önbelleğin ne kadar işe yaradığının en önemli göstergesidir.

`argMax(Value, TimeUnix)`, "en son zamandaki değer" demektir. Bu metrikler **kümülatiftir**: Redis açıldığından beri artarak sayarlar, bu yüzden son değer toplamı verir.

## 9.7 Hazır dashboard'lar

ClickStack belgeleri Nginx, PostgreSQL ve Redis için hazır dashboard'lar sunuyor. Bunlar dashboard'un tanımını içeren JSON dosyaları. `pano-indir.sh` betiği dördünü indirir:

```bash
./pano-indir.sh
```

```text
İndirildi: panolar/nginx-logs-dashboard.json
İndirildi: panolar/postgres-metrics-dashboard.json
İndirildi: panolar/postgres-logs-dashboard.json
İndirildi: panolar/redis-metrics-dashboard.json
Oluşturuldu: panolar/postgres-metrics-dashboard-sum.json
Oluşturuldu: panolar/nginx-logs-dashboard-filtreli.json
```

Son iki satırdaki "düzeltilmiş" kopyaların neden gerektiğini birazdan göreceğiz.

İçe aktarmak için arayüzde **Dashboards** sayfasına gidin ve sağ üstteki **Import** düğmesine tıklayın. JSON dosyasını seçtiğinizde ClickStack, dashboard'daki her kutunun hangi veri kaynağını kullanacağını sorar. Bizim kurulumumuzda doğru kaynakları (`Metrics` ya da `Logs`) kendisi seçti:

![Dashboard içe aktarma ekranı](gorseller/bolum-09/02-ice-aktarma.png)

**Finish Import** düğmesine bastığınızda dashboard oluşturulur.

### PostgreSQL dashboard'u: iki boş kutu

![Belgelerdeki PostgreSQL dashboard'u, bizim verimizle](gorseller/bolum-09/03-postgres-orijinal.png)

Altı kutunun dördü dolu, ama **Active connections** ve **Database size growth** boş. Veri var, bunu ClickHouse'ta gördük. Sebebi dashboard'un JSON dosyasında: Bu iki kutu `postgresql.backends` ve `postgresql.db_size` metriklerini **gauge** türünde arıyor. Bölüm 4'te gördüğümüz gibi ClickStack her metrik türünü ayrı bir tabloda tutar. Bizim Collector sürümümüzde bu iki metrik `sum` türünde üretiliyor:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT MetricName, IsMonotonic, argMax(Value, TimeUnix) AS son_deger
  FROM otel_metrics_sum
  WHERE ServiceName = 'postgresql'
    AND MetricName IN ('postgresql.backends', 'postgresql.db_size', 'postgresql.commits')
  GROUP BY MetricName, IsMonotonic ORDER BY MetricName"
```

```text
   ┌─MetricName──────────┬─IsMonotonic─┬─son_deger─┐
1. │ postgresql.backends │ false       │         1 │
2. │ postgresql.commits  │ true        │       259 │
3. │ postgresql.db_size  │ false       │   7785619 │
   └─────────────────────┴─────────────┴───────────┘
```

Yani dashboard `otel_metrics_gauge` tablosuna bakıyor, veri ise `otel_metrics_sum` tablosunda. `IsMonotonic` sütunu da önemli bir şey söylüyor. `postgresql.commits` **monoton** bir sayaçtır: Yalnızca artar. Bağlantı sayısı ve veritabanı boyutu ise artıp azalabilir. Bölüm 4'teki `UpDownCounter` türü budur ve OTLP'de `sum` olarak, `IsMonotonic = false` işaretiyle taşınır.

`pano-indir.sh`, bu iki kutudaki türü `sum` yapan bir kopya üretir (`postgres-metrics-dashboard-sum.json`). Onu içe aktardığımızda kutular doldu:

![Metrik türü sum yapılmış PostgreSQL dashboard'u](gorseller/bolum-09/04-postgres-sum.png)

Ama dikkatli bakın: **Active connections** kutusu çoğu dakikada sıfır gösteriyor. Oysa SQL ile bakınca değerin hiçbir zaman 1'in altına düşmediğini göreceğiz. ClickStack'in bu kutu için ürettiği SQL'i ClickHouse'un sorgu kayıtlarında (`system.query_log`) bulduk. Kilit kısım şu:

```sql
IF(AggregationTemporality = 1, Value,
   greatest(Value - lagInFrame(toNullable(Value), 1, NULL)
            OVER (PARTITION BY AttributesHash ORDER BY TimeUnix ASC), 0)) AS Rate
```

ClickStack, `sum` türündeki bir metriği her zaman **bir önceki değere göre artış** olarak çiziyor (`Value - önceki değer`, sıfırın altına düşmeyecek şekilde). Monoton bir sayaç için doğru davranış budur: "Saniyede kaç commit oldu?" sorusunun cevabı artıştır. Ama bağlantı sayısı gibi bir değer için "kaç bağlantı arttı?" sorusu pek anlamlı değil. Kutunun toplama işlevini `max` yerine `last_value` yaptığımızda da sonuç değişmedi. ClickStack yine artışı kullandı.

Bağlantı sayısının kendisini görmek için şimdilik SQL kullanmamız gerekiyor:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT toStartOfMinute(TimeUnix) AS dakika, max(Value) AS baglanti
  FROM otel_metrics_sum
  WHERE MetricName = 'postgresql.backends' AND ServiceName = 'postgresql'
  GROUP BY dakika ORDER BY dakika"
```

```text
   ┌──────────────dakika─┬─baglanti─┐
1. │ 2026-12-21 00:03:00 │        2 │
2. │ 2026-12-21 00:04:00 │        1 │
3. │ 2026-12-21 00:05:00 │        1 │
4. │ 2026-12-21 00:06:00 │        1 │
   └─────────────────────┴──────────┘
```

Trafik sırasında 2, sonra 1 bağlantı. Katalog servisi her sorgudan sonra bağlantısını kapattığı için geriye kalan tek bağlantı, ölçümü yapan ajanın kendi bağlantısı. Bölüm 12'de dashboard'lara SQL tabanlı kutular eklemeyi öğreneceğiz ve bu grafiği orada doğru biçimde çizeceğiz.

### Nginx dashboard'u: yanlış sayılan istekler

Nginx dashboard'unda sorunlar daha sinsiydi:

![Belgelerdeki Nginx dashboard'u, bizim verimizle](gorseller/bolum-09/05-nginx-orijinal.png)

- **Requests over time** grafiği bir dakikada 500'ün üzerine çıkıyor. Oysa Nginx'e toplam 100 istek gönderdik.
- **Status code counts** tablosunda, durum kodu boş olan 1700 küsur satırlık bir grup var.
- **Errors over time** kutusu `Error loading chart` hatası veriyor.

Üçünün sebebi aynı: Dashboard'un kutularında **hiçbir filtre yok**. "Nginx log'larını say" demiyorlar, "log'ları say" diyorlar. Bizim kurulumumuzda log kaynağında Nginx'in yanında katalog, web ve PostgreSQL log'ları da var. Durum kodu boş olan satırlar onların log'ları. Hata veren kutunun koşulu ise `toInt32(LogAttributes['status']) >= 400`. ClickHouse'un sorgu kayıtlarında hatanın tam metnini bulduk:

```text
Code: 32. DB::Exception: Attempt to read after eof: Cannot parse Int32 from String,
because value is too short: while executing 'FUNCTION toInt32(LogAttributes.key_status : 0) ...
```

`toInt32` boş bir metni sayıya çeviremiyor ve hata veriyor. Nginx dışındaki log'larda `status` alanı olmadığı için değer boş geliyor. Bölüm 5'te `toFloat64OrZero` kullanmamızın sebebi de buydu: `OrZero` ile biten dönüşüm fonksiyonları, çeviremedikleri değer için hata vermek yerine sıfır döndürür.

Çözüm basit: Her kutuya `ServiceName:"nginx"` filtresini eklemek. `pano-indir.sh`'nin ürettiği `nginx-logs-dashboard-filtreli.json` tam olarak bunu yapar. İçe aktarınca her şey yerine oturdu: 100 istek, 20 hata, 80 ve 20'lik durum kodu dağılımı.

![Filtre eklenmiş Nginx dashboard'u](gorseller/bolum-09/06-nginx-filtreli.png)

Aynı sonucu dosyayı değiştirmeden de alabilirsiniz: Orijinal dashboard'u açın, üstteki arama kutusuna `ServiceName:"nginx"` yazın ve **Run**'a basın. Bunu da denedik, kutuların hepsi düzeldi.

> **Dikkat:** Hazır dashboard'lar bir başlangıç noktasıdır, doğruluğu kanıtlanmış bir ölçüm aracı değil. Yazıldıkları ortamda, yani belgelerdeki örnek veriyle çalışırlar. Sizin ortamınızda metrik türleri, log alanlarının adları ya da aynı tablodaki diğer veriler farklı olabilir. Bir dashboard'u içe aktardıktan sonra en az bir kutusunun sayısını SQL ile ya da arama ekranında kendiniz doğrulayın. Bizim durumumuzda Nginx dashboard'u, hiçbir uyarı vermeden olduğundan kat kat fazla istek gösteriyordu.

## 9.8 Uygulamalar artık ajandan geçiyor

Son olarak, `web` ve `katalog` servislerinin verisinin ajan üzerinden ulaştığını doğrulayalım:

```bash
docker exec clickstack clickhouse-client --format PrettyCompact --query "
  SELECT ServiceName, count() FROM otel_traces
  WHERE Timestamp > now() - INTERVAL 10 MINUTE GROUP BY ServiceName"
```

```text
   ┌─ServiceName─┬─count()─┐
1. │ katalog     │     210 │
2. │ web         │     300 │
   └─────────────┴─────────┘
```

Uygulamalar API anahtarı göndermediği hâlde span'ler ClickStack'te. Anahtarı ajan ekledi.

## Temizlik

Bir sonraki bölümlerde bu yığını kullanmaya devam edeceğiz. Açık bırakabilirsiniz. Durdurmak isterseniz:

```bash
docker compose down
```

Bölüm 7'deki uygulamaya dönmek isterseniz, önce bu yığını `docker compose down` ile durdurun. İki bölüm aynı proje adını (`kitapci`) ve aynı servis adlarını kullanır.

## Özet

- Koduna dokunamadığınız bileşenler de **log dosyaları** ve **istatistikler** aracılığıyla izlenebilir. Ajan, log'ları `file_log` alıcısıyla, istatistikleri bileşene özel alıcılarla (`postgresql`, `redis`) toplar.
- Nginx log'larını JSON biçiminde yazın ve `json_parser` ile okuyun. HTTP durum kodunu log seviyesine çevirmek için `severity` eşlemesinde `2xx`, `4xx` gibi aralıklar kullanılabilir. Seviye metninin düzgün görünmesi için `overwrite_text: true` gerekir.
- Resmî Nginx imajında `access.log` bir **kısayoldur** (`/dev/stdout`). Dosyaya yazmak için farklı bir ad kullanın.
- PostgreSQL log'larını `csvlog` biçiminde yazdırın. `log_min_duration_statement` yavaş sorguları yakalar.
- `filter` işlemcisi işe yaramayan log'ları ClickStack'e ulaşmadan atar. Örneğimizde sağlık kontrolü log'ları, PostgreSQL log'larının yarıya yakınıydı.
- PostgreSQL izlemesi için yalnızca `pg_monitor` rolüne sahip ayrı bir kullanıcı kullanın.
- ClickStack, `sum` türündeki metrikleri her zaman **artış** olarak çizer. Bağlantı sayısı gibi artıp azalabilen değerlerin kendisini görmek için şimdilik SQL gerekir.
- Hazır dashboard'ları içe aktardıktan sonra mutlaka **doğrulayın**. Belgelerdeki PostgreSQL dashboard'unda iki kutu boş kaldı, Nginx dashboard'u ise filtre eksikliği yüzünden bütün log'ları istek diye saydı.

## Kendinizi sınayın

1. Nginx'in `request_time` ve `upstream_response_time` değerleri arasındaki fark size ne söyler?
2. PostgreSQL'in CSV log'larını okurken `multiline` ayarını atlarsanız, çok satırlı bir sorgu içeren log kaydına ne olur?
3. `filter` işlemcisiyle log atmak ile log'ları ClickHouse'a yazıp TTL ile silmek arasındaki fark nedir?
4. Bir dashboard'daki "Active connections" grafiği sürekli sıfır gösteriyor, ama veritabanında açık bağlantılar olduğunu biliyorsunuz. Hangi iki olasılığı kontrol edersiniz?
5. Log attribute'larındaki sayısal bir alanı karşılaştırırken neden `toInt32` yerine `toInt32OrZero` kullanmak daha güvenlidir?
