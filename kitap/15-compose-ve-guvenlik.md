# Bölüm 15 — Docker Compose ile Kurulum ve Güvenlik

Bölüm 3'ten beri tek bir container ile çalışıyoruz: `clickstack-all-in-one`. İçinde ClickHouse, MongoDB, Collector ve arayüz bir arada. Öğrenmek için çok uygun: Tek komutla kalkıyor, tek komutla gidiyor. Ama bir ekibin her gün kullanacağı bir sistem için yeterli değil. Bir taşınma kutusu gibi düşünün: Her şeyi tek kutuya koymak taşırken pratiktir. Eve yerleştiğinizde ise mutfak eşyaları mutfağa, kitaplar rafa gider.

Bu bölümde ClickStack'i bileşenlerine ayırıp her birini kendi container'ında çalıştıracağız. Bunu yaparken bir kontrol listesi de izleyeceğiz: parolalar, yetkiler, açık portlar, HTTPS ve sistemin kendi kendine ayakta kalması.

**Bu bölümde:**

- ClickStack'in bileşenlerini ve resmî Compose dosyasını,
- Gizli değerleri üretmeyi ve saklamayı,
- ClickHouse'ta en az yetkiyle kullanıcı tanımlamayı,
- Arayüzü HTTPS arkasına almayı,
- Docker'da port açmanın güvenlik tuzaklarını,
- Kurulumu uçtan uca sınamayı öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-15-compose/`

## 15.1 Tek container neden yetmez?

All-in-one imajının sınırları şunlar:

- **Hepsi birlikte yaşar, birlikte ölür.** Arayüzü yeniden başlatmak isterseniz ClickHouse da yeniden başlar. Veri yazımı o sırada durur.
- **Ayrı ayrı büyütülemez.** Veri arttığında ClickHouse'a daha çok bellek ve disk gerekir, arayüze gerekmez. Tek container'da bunları ayıramazsınız.
- **Varsayılanlar deneme içindir.** İçerideki ClickHouse'ta, parolası kullanıcı adıyla aynı olan `api` ve `worker` kullanıcıları var ve her adresten bağlanabiliyorlar (Bölüm 3'teki uyarıyı hatırlayın). Bu parolalar imajı inceleyen herkesçe biliniyor.
- **Düzgün kapanmaz.** Bölüm 8'deki denemelerimizde `docker stop` yaklaşık 10 saniye sürdü ve container 137 koduyla, yani zorla öldürülerek kapandı. Collector'ın tamponundaki veri bu sırada kaybolabilir. Bunu Bölüm 19'da ayrıntılı inceleyeceğiz.

ClickStack belgeleri de all-in-one imajını tanıtımlar ve yerel denemeler için uygun buluyor, üretimde kullanılmaması gerektiğini söylüyor. Gerekçelerinden biri yukarıdaki ikinci madde: Bileşenler birbirinden yalıtılmadığı için CPU ve bellek için yarışıyorlar. Belgeler, hata toleransının gerekmediği ve tek sunucunun yettiği üretim kurulumları için Docker Compose'u uygun görüyor. Bunun için bileşenler ayrı imajlar olarak yayımlanıyor.

## 15.2 Beş bileşen

Kuracağımız sistem beş servisten oluşuyor:

```text
                  ┌──────────── clickstack-ic (iç ağ) ─────────────┐
Tarayıcı ─ 8443 ─►│ nginx (HTTPS) ──► app (arayüz + API) ──► db     │
                  │                    │      ▲           (MongoDB) │
                  │                    │      │ OpAMP               │
                  │                    ▼      │                     │
Uygulamalar ─ 4317/4318 ─► otel-collector ──► ch-server (ClickHouse)│
                  └─────────────────────────────────────────────────┘
```

| Servis | İmaj | Görevi |
|---|---|---|
| `ch-server` | `clickhouse/clickhouse-server:26.10.3.7-alpine` | Telemetri verisini saklar |
| `db` | `mongo:5.0.32-focal` | Kullanıcıları, dashboard'ları, alarmları, ayarları saklar |
| `otel-collector` | `clickhouse/clickstack-otel-collector:2.49.0` | OTLP alır, ClickHouse'a yazar |
| `app` | `clickhouse/clickstack:2.49.0` | Arayüz ve API |
| `nginx` | `nginx:1.30.9-alpine` | Arayüzün önünde HTTPS |

İlk dördü ClickStack'in resmî Compose dosyasında da var. Bu dosya ClickStack'in GitHub deposunda duruyor. Biz 2.49.0 sürümünün etiketindeki dosyayı inceleyip kendi dosyamızı ondan türettik. Resmî dosyayla farklarımız şunlar:

| Konu | Resmî dosya | Bizim dosyamız |
|---|---|---|
| İmaj sürümü | `2` (büyük sürüm etiketi, kendiliğinden güncellenir) | `2.49.0` (sabit) |
| ClickHouse `default` kullanıcısı | Parolasız | Yok. Yerine parolalı `yonetici` var |
| Collector'ın ClickHouse kullanıcısı | `default` | Yalnızca yazma yetkili `clickstack_ingest` |
| Arayüzün ClickHouse kullanıcısı | `default` | Yalnızca okuma yetkili `clickstack_ui` |
| MongoDB | Parolasız | Parolalı |
| `EXPRESS_SESSION_SECRET` | Boş | Rastgele üretilmiş |
| Kullanım istatistikleri | Açık (`USAGE_STATS_ENABLED=true`) | Kapalı |
| Arayüz | HTTP, 8080 ve 8000 portları dışarıda | HTTPS, yalnızca 8443 dışarıda |
| Collector portları | 4317, 4318, 13133, 24225, 8888 | Yalnızca 4317 ve 4318 |
| Veritabanı | `default` | `otel` |
| Sağlık kontrolü, log döndürme | Yok | Var |

> **Not:** Resmî dosyadaki `USAGE_STATS_ENABLED` değişkeni, arayüzün anonim kullanım istatistiklerini geliştiricilere göndermesini sağlar. Varsayılan değeri `true`. Bu bir arka kapı değil, birçok açık kaynak projede bulunan bir özellik. Ama kurumsal bir ağda dışarıya giden her bağlantının bilinmesi gerekir. Biz kapattık.

## 15.3 Gizli değerler

Bu kurulumda beş gizli değer var: ClickHouse'un üç kullanıcısının parolaları, MongoDB parolası ve oturum anahtarı (`EXPRESS_SESSION_SECRET`). Oturum anahtarı, arayüzün tarayıcıya verdiği oturum çerezini imzalar. Bu anahtarı bilen biri, kendine geçerli bir oturum çerezi üretebilir.

Bunları elle uydurmak yerine `hazirla.sh` betiği üretiyor:

```bash
cd ornekler/bolum-15-compose
./hazirla.sh
```

```text
.env üretildi (parolalar rastgele).
Kendinden imzalı TLS sertifikası üretildi: tls/clickstack.crt
```

Betik, parolaları `openssl rand -hex 24` ile üretip `.env` dosyasına yazıyor. Onaltılık (hex) karakterler seçtik, çünkü `@`, `/` gibi özel karakterler bağlantı adreslerinin (`mongodb://kullanıcı:parola@...`) içinde sorun çıkarır. 48 karakterlik bir onaltılık parola, tahmin edilemeyecek kadar uzun.

Üretilen dosyaya bakın:

```bash
ls -la .env tls/
```

```text
-rw------- 1 ender ender  756 Dec 21 04:33 .env
...
-rw-rw-r-- 1 ender ender 1151 Dec 21 04:33 clickstack.crt
-rw------- 1 ender ender 1704 Dec 21 04:33 clickstack.key
```

`.env` ve sertifikanın gizli anahtarı yalnızca sahibince okunabilir (`-rw-------`). Klasördeki `.gitignore` dosyası da bunların kaynak kontrolüne girmesini engelliyor. Betik var olan dosyalara dokunmaz. Parolalar bir kez üretilir ve hep aynı kalır. Bu önemli, çünkü ClickHouse ve MongoDB parolaları ilk açılışta veritabanına yazılır. `.env`'yi silip yeniden üretirseniz yeni parolalar eski verilerle uyuşmaz.

> **Dikkat:** `.env` dosyası bu kurulumun anahtarlığı. Yedeğini güvenli bir yerde (bir parola yöneticisinde ya da şirketinizin gizli değer kasasında) tutun. Daha büyük kurulumlarda bu değerler Docker Secrets, HashiCorp Vault ya da bulut sağlayıcınızın gizli değer servisi ile yönetilir.

## 15.4 ClickHouse: En az yetki

**En az yetki ilkesi** basittir: Her bileşen işini yapmaya yetecek kadar yetkiye sahip olmalı, fazlasına değil. Collector'ın veri silmesine gerek yok. Arayüzün de veri yazmasına gerek yok. Biri ele geçirilirse verebileceği zarar, yetkisiyle sınırlı kalır.

ClickHouse imajı, ilk açılışta `/docker-entrypoint-initdb.d/` klasöründeki betikleri bir kez çalıştırır. Bizim betiğimiz (`clickhouse/kullanicilar.sh`) şunu yapıyor:

```sql
CREATE DATABASE IF NOT EXISTS otel;

-- Collector: tabloları oluşturur ve veri yazar
CREATE USER IF NOT EXISTS clickstack_ingest IDENTIFIED WITH sha256_password BY '...';
GRANT SELECT, INSERT, CREATE DATABASE, CREATE TABLE, CREATE VIEW, ALTER SETTINGS
  ON otel.* TO clickstack_ingest;

-- Arayüz: yalnızca okur
CREATE USER IF NOT EXISTS clickstack_ui IDENTIFIED WITH sha256_password BY '...'
  SETTINGS readonly = 2;
GRANT SELECT ON otel.* TO clickstack_ui;
```

Compose dosyasındaki `CLICKHOUSE_USER: yonetici` ve `CLICKHOUSE_PASSWORD` değişkenleri de ClickHouse imajına parolasız `default` kullanıcısı yerine parolalı bir yönetici kullanıcısı oluşturmasını söylüyor.

Burada belgelerden bir sapma yaşadık. ClickStack belgeleri Collector kullanıcısı için `SELECT, INSERT, CREATE DATABASE, CREATE TABLE, CREATE VIEW` yetkilerini öneriyor. Bu yetkilerle ilk denemede Collector'ın günlüğünde şu uyarılar çıktı:

```text
[seed] WARNING: could not set the text index block size on otel_logs: code: 497, message:
clickstack_ingest: Not enough privileges. To execute this query, it's necessary to have
the grant ALTER SETTINGS ON otel.otel_logs
```

Collector tabloları oluşturduktan sonra metin indekslerinin bir ayarını değiştirmeye çalışıyor ve bunun için `ALTER SETTINGS` yetkisi gerekiyor. Uyarı ölümcül değil, Collector çalışmaya devam etti. Ama ayar uygulanmadan kaldı. Yetkiyi ekleyip kurulumu sıfırdan başlattığımızda uyarılar kayboldu. Kitaptaki betik bu yetkiyi içeriyor.

Arayüz kullanıcısındaki `readonly = 2` ayarı da belgelerden geliyor. `readonly = 1` olsaydı kullanıcı sorgu ayarlarını da değiştiremezdi. Arayüz ise her sorguda bazı ayarlar gönderiyor (tarih biçimi, okunacak en fazla satır gibi). `readonly = 2`, ayar değiştirmeye izin verip veri yazmayı yasaklıyor.

## 15.5 Collector ve şema

Collector ilk açıldığında tabloları kendisi oluşturur. Günlüğünde bunu görebilirsiniz:

```bash
docker compose up -d
docker compose logs otel-collector | grep seed
```

```text
[seed] Target database: otel
[seed] Successfully connected to ClickHouse
[seed] Table TTLs: logs=720h traces=720h metrics=720h sessions=720h (default 720h)
[seed] OK   00001_create_database.sql (385.24µs)
[seed] OK   00002_otel_logs.sql (17.57ms)
[seed] OK   00003_otel_metrics.sql (40.66ms)
[seed] OK   00004_hyperdx_sessions.sql (7.92ms)
[seed] OK   00005_otel_traces.sql (8.95ms)
[seed] OK   00006_otel_logs_rollups.sql (20.99ms)
[seed] OK   00007_otel_traces_rollups.sql (17.73ms)
[seed] Schema seed completed successfully
```

`Table TTLs` satırına dikkat edin: Veriler varsayılan olarak 720 saat, yani 30 gün saklanıyor. Bunu bir sonraki bölümde değiştireceğiz. `rollups` tabloları, hangi alanda hangi değerlerin bulunduğunu 15 dakikalık dilimlerle özetleyen yardımcı tablolar. Arayüz bunları filtre ve öneri listelerini hızlı doldurmak için kullanıyor.

Collector'ın ortam değişkenleri, hangi kullanıcıyla ve hangi veritabanına yazacağını söylüyor:

```yaml
  otel-collector:
    environment:
      CLICKHOUSE_ENDPOINT: tcp://ch-server:9000?dial_timeout=10s
      CLICKHOUSE_USER: clickstack_ingest
      CLICKHOUSE_PASSWORD: ${CH_INGEST_SIFRE}
      HYPERDX_OTEL_EXPORTER_CLICKHOUSE_DATABASE: otel
      OPAMP_SERVER_URL: http://app:4320
```

`OPAMP_SERVER_URL`, Collector'ı arayüze bağlıyor. Bölüm 2'de OpAMP'tan söz etmiştik: Arayüz, Collector'ın ayarlarını bu protokolle uzaktan yönetiyor. API anahtarları da Collector'a bu yolla ulaşıyor.

Bu bağlantının ilginç bir sonucu var. Kurulumu ilk başlattığımızda, henüz kimse hesap oluşturmamışken, 4318 portuna istek gönderdik ve bağlantı karşıdan kesildi. Collector container'ının içinde dinlenen portlara baktığımızda 4317 ve 4318 listede yoktu. Collector, OTLP alıcılarını ancak arayüzde bir hesap ve dolayısıyla bir API anahtarı oluştuktan sonra açıyor. Anahtarı olmayan bir sistem, kimseden veri kabul etmiyor. Güvenli bir varsayılan.

Collector'ın bir alışkanlığını daha gördük: Kendi metriklerini de ClickHouse'a yazıyor. `otel_metrics_sum` tablosunda `otelcol-hyperdx` servis adıyla 17 farklı metrik vardı. Örneğin `otelcol_exporter_sent_log_records` metriği, Collector'ın ClickHouse'a kaç log yazdığını sayıyor. Collector'ın kendisini izlemek için hazır bir kaynak.

## 15.6 Arayüz

Arayüzün en önemli iki ortam değişkeni, ilk hesap oluşturulduğunda tanımlanacak bağlantıyı ve kaynakları belirliyor:

```yaml
DEFAULT_CONNECTIONS: '[{"name":"Local ClickHouse","host":"http://ch-server:8123",
                        "username":"clickstack_ui","password":"${CH_UI_SIFRE}"}]'
DEFAULT_SOURCES: '[{"from":{"databaseName":"otel","tableName":"otel_logs"}, ...'
```

`DEFAULT_SOURCES` uzun bir JSON. Resmî dosyadakinin aynısı, yalnızca veritabanı adları `default` yerine `otel`. Hesabı oluşturduktan sonra **Team settings** → **Connections** sayfasında bağlantının `clickstack_ui` kullanıcısıyla kurulduğunu görebilirsiniz:

![Arayüzün ClickHouse bağlantısı, okuma yetkili kullanıcıyla](gorseller/bolum-15/03-baglanti.png)

Parola **[Configured]** olarak gösteriliyor, açıkça değil.

Diğer ayarlar:

- **`MONGO_URI`**: `mongodb://clickstack:${MONGO_SIFRE}@db:27017/hyperdx?authSource=admin`. MongoDB'ye parolayla bağlanıyor.
- **`EXPRESS_SESSION_SECRET`**: 15.3'te ürettiğimiz oturum anahtarı.
- **`FRONTEND_URL`**: `https://localhost:8443`. Arayüzün kendi adresini bilmesi, bağlantılar ve yönlendirmeler için gerekli. Bölüm 13'teki alarm bildirimlerindeki bağlantılar bu adresle başlıyor.
- **`init: true`**: Container'da küçük bir başlatıcı süreç çalıştırır. Kapatma sinyallerinin uygulamaya iletilmesini sağlar.

> **Not:** Yeni kurulum boş başlar. All-in-one kurulumdaki veriler, dashboard'lar ve alarmlar buraya taşınmaz. Dashboard'larınızı Bölüm 12'deki gibi JSON olarak dışarı aktarıp yeni kuruluma içeri aktarabilirsiniz.

## 15.7 HTTPS

Arayüze HTTP ile bağlanırsanız parolanız ve oturum çereziniz ağda açık metin olarak gider. Aynı kafedeki biri bunları okuyabilir. Bu yüzden arayüzün önüne HTTPS koyuyoruz. TLS şifrelemesini Nginx yapıyor ve isteği iç ağdaki `app` servisine iletiyor (`nginx/clickstack.conf`):

```nginx
server {
  listen 443 ssl;
  ssl_certificate     /etc/nginx/tls/clickstack.crt;
  ssl_certificate_key /etc/nginx/tls/clickstack.key;
  ssl_protocols       TLSv1.2 TLSv1.3;

  location / {
    proxy_pass http://app:8080;
    proxy_set_header X-Forwarded-Proto https;
    ...
  }
}
```

`hazirla.sh`'nin ürettiği sertifika **kendinden imzalı**. Şifreleme gerçek, ama sertifikayı tanınmış bir kuruluş onaylamadığı için tarayıcınız "bağlantınız gizli değil" diye uyaracak. Deneme için uyarıyı geçebilirsiniz. Gerçek bir kurulumda şirketinizin sertifika otoritesinden ya da Let's Encrypt gibi ücretsiz bir otoriteden alınmış bir sertifika kullanın. Dosyaları `tls/` klasörüne aynı adlarla koymanız yeterli.

![HTTPS üzerinden giriş sayfası](gorseller/bolum-15/01-https-giris.png)

HTTPS'in bir yan etkisini de doğruladık. Giriş yaptıktan sonra arayüzün verdiği `connect.sid` çerezi `HttpOnly` ve `Secure` olarak işaretli. `HttpOnly`, sayfadaki JavaScript'in çereze erişmesini engeller. `Secure` ise tarayıcının çerezi yalnızca HTTPS bağlantılarında göndermesini sağlar.

> **Not:** ClickStack belgeleri OTLP portları (4317, 4318) için de TLS önerir. Biz bu bölümde yalnızca arayüzü HTTPS'e aldık. Uygulamalarınız Collector'a internet ya da güvenmediğiniz bir ağ üzerinden bağlanıyorsa, OTLP trafiğini de şifrelemelisiniz. Bunun bir yolu, Collector'ın önüne de TLS sonlandıran bir vekil koymaktır.

## 15.8 Portlar: Docker'ın güvenlik duvarı tuzağı

Bir Linux sunucusunda `ufw` gibi bir güvenlik duvarı açtınız ve yalnızca 22 ile 443 portlarına izin verdiniz. Docker'da `ports: - "8123:8123"` yazdığınızda ClickHouse'a dışarıdan ulaşılabilir mi? Çoğu kişinin cevabı "hayır" olur. Doğru cevap "evet". Docker, port yönlendirmek için kendi `iptables` kurallarını ekler ve bu kurallar `ufw` kurallarından önce işlenir. ClickStack belgeleri de bu konuda açıkça uyarıyor.

Bu yüzden en güvenli yol, gerekmeyen portları hiç açmamaktır. Bizim kurulumumuzda dışarıya yalnızca üç port açık:

```bash
docker compose ps --format 'table {{.Service}}\t{{.Status}}\t{{.Ports}}'
```

```text
SERVICE          STATUS                    PORTS
app              Up 23 seconds (healthy)
ch-server        Up 34 seconds (healthy)   8123/tcp, 9000/tcp, 9009/tcp
db               Up 34 seconds (healthy)   27017/tcp
nginx            Up 23 seconds             80/tcp, 0.0.0.0:8443->443/tcp, [::]:8443->443/tcp
otel-collector   Up 23 seconds (healthy)   0.0.0.0:4317-4318->4317-4318/tcp, ...
```

`ch-server` satırındaki `8123/tcp, 9000/tcp` ifadeleri, bu portların yalnızca iç ağda açık olduğunu gösterir. Başında `0.0.0.0:` olanlar dışarıya açık portlardır. Sınayalım:

```bash
curl -sk -o /dev/null -w "HTTPS arayüz: %{http_code}\n" https://localhost:8443/
curl -s -o /dev/null -w "HTTP 8080: %{http_code}\n" --max-time 3 http://localhost:8080/
curl -s --max-time 3 localhost:8123/ping || echo "ClickHouse 8123: kapalı"
```

```text
HTTPS arayüz: 200
HTTP 8080: 000
ClickHouse 8123: kapalı
```

Arayüze yalnızca HTTPS ile ulaşılıyor. ClickHouse ve MongoDB dışarıdan görünmüyor.

> **İpucu:** Bir portu yalnızca sunucunun kendisinden erişilebilir yapmak için `"127.0.0.1:8123:8123"` biçimini kullanın. Bölüm 13'teki webhook alıcısında ve Bölüm 14'teki vitrinde böyle yapmıştık. ClickHouse'a geçici olarak kendi bilgisayarınızdan bağlanmanız gerekirse, portu açmak yerine `docker compose exec ch-server clickhouse client ...` kullanın.

## 15.9 Ayakta kalmak

Üretimdeki bir sistemin yalnızca çalışması yetmez. Sorun yaşadığında kendini toparlaması da gerekir. Compose dosyasında bunun için birkaç ayar var:

- **`healthcheck`**: ClickHouse için `http://127.0.0.1:8123/ping`, MongoDB için `db.adminCommand('ping')`. Docker bu komutları düzenli çalıştırır ve servisin sağlıklı olup olmadığını bilir.
- **`depends_on: condition: service_healthy`**: Collector ve arayüz, ClickHouse ve MongoDB sağlıklı olana kadar başlamaz. İlk açılışta "veritabanına bağlanamadım" hatalarını önler.
- **`restart: unless-stopped`**: Bir servis çökerse ya da sunucu yeniden başlarsa Docker onu yeniden başlatır. Siz elle durdurmadıkça.
- **Log döndürme**: Docker'ın varsayılan log sürücüsü container çıktılarını sınırsız büyüyen dosyalara yazar. Aylar sonra diskin dolmasının sık görülen sebeplerinden biridir. `max-size: "10m"` ve `max-file: "3"` ile her container en fazla 30 MB log tutar. Bu ayarı dosyanın başındaki `x-gunluk` bloğunda bir kez tanımlayıp her servise `<<: *gunluk` ile ekledik.
- **`ulimits: nofile`**: ClickHouse çok sayıda dosya açar. Belgeleri yüksek bir açık dosya sınırı önerir.

Durdurma davranışını da ölçtük:

```bash
time docker compose stop
```

Bütün yığın 3,5 saniyede durdu. Çıkış kodları ClickHouse, MongoDB, Collector ve Nginx için `0`, yani düzgün kapanma. Arayüz `143` koduyla çıktı: 128 + 15, yani SIGTERM sinyaliyle sonlandırılmış, zorla öldürülmemiş. All-in-one'ın 10 saniye bekleyip 137 koduyla zorla kapanmasıyla karşılaştırın. Collector'ın düzgün kapanması, tamponundaki verinin ClickHouse'a yazıldığı anlamına geliyor.

Yığını yeniden başlattığımızda veriler ve hesap yerindeydi. ClickHouse verisi `.volumes/clickhouse`, MongoDB verisi `.volumes/mongo` klasöründe duruyor.

## 15.10 Uçtan uca sınama

Kurulumu sınamak için `dogrula.sh` betiğini yazdık. Önce arayüzde (`https://localhost:8443`) hesap oluşturun, **Team settings** → **API keys** sayfasından anahtarı alın:

```bash
export CLICKSTACK_API_KEY=...
./dogrula.sh
```

```text
1) OTLP/HTTP ile log gönderiliyor (işaret: dogrulama-1797817118)
   HTTP 200
   Anahtarsız deneme: HTTP 401
2) Collector'ın yazması bekleniyor (7 sn)...
   clickstack_ui ile okunan satır sayısı: 1
3) Yetki denemeleri (hepsinin reddedilmesi gerekir)
   clickstack_ui INSERT     : Code: 497 (ACCESS_DENIED)
   clickstack_ui DROP       : Code: 497 (ACCESS_DENIED)
   clickstack_ingest DROP   : Code: 497 (ACCESS_DENIED)
   clickstack_ingest system : Code: 497 (ACCESS_DENIED)
   default kullanıcısı      : Code: 516 (AUTHENTICATION_FAILED)
```

Her satır bir güvenlik iddiasını sınıyor:

- Anahtarla gönderilen log kabul edildi, anahtarsız gönderim `401` ile reddedildi.
- Arayüz kullanıcısı veriyi okuyabiliyor ama yazamıyor ve silemiyor.
- Collector kullanıcısı yazabiliyor ama tablo silemiyor ve ClickHouse'un kullanıcı listesini okuyamıyor.
- Parolasız `default` kullanıcısı artık yok.

Gönderdiğimiz loglar arayüzde de görünüyor:

![Yeni kurulumda ilk veriler](gorseller/bolum-15/02-ilk-veri.png)

Bir güvenlik ayarını "yaptım" demek yetmez. Ayarın gerçekten işe yaradığını bir denemeyle göstermek gerekir. Bu betiği kurulumda her değişiklik yaptığınızda yeniden çalıştırabilirsiniz.

## 15.11 Kontrol listesi

| Kontrol | Bu bölümde |
|---|---|
| İmaj sürümleri sabit mi? | `2.49.0`, `26.10.3.7-alpine` ... |
| Parolasız kullanıcı kaldı mı? | ClickHouse `default` yok, MongoDB parolalı |
| Her bileşenin kendi, kısıtlı kullanıcısı var mı? | `clickstack_ingest`, `clickstack_ui` |
| Gizli değerler rastgele mi ve kaynak kontrolünün dışında mı? | `hazirla.sh`, `.gitignore`, dosya izinleri 600 |
| Oturum anahtarı ayarlı mı? | `EXPRESS_SESSION_SECRET` |
| Arayüz HTTPS arkasında mı? | Nginx, 8443 |
| Yalnızca gereken portlar mı açık? | 8443, 4317, 4318 |
| Veri gönderimi anahtar istiyor mu? | Anahtarsız istek `401` |
| Servisler çökünce yeniden başlıyor mu? | `restart: unless-stopped`, sağlık kontrolleri |
| Container logları diski doldurabilir mi? | Log döndürme, servis başına en fazla 30 MB |
| Dışarıya gereksiz bağlantı var mı? | Kullanım istatistikleri kapalı |
| Veri ne kadar saklanıyor? | Varsayılan 30 gün. Bölüm 16'da ayarlayacağız |
| Yedek alınıyor mu? | Henüz hayır. Bölüm 19'da ele alacağız |

## Temizlik

Sonraki bölümlerde yeniden all-in-one kurulumla devam edeceğiz, çünkü önceki bölümlerin verisi orada. Compose yığınını kapatıp all-in-one'ı geri açın:

```bash
cd ornekler/bolum-15-compose && docker compose down
docker start clickstack
```

`docker compose down` container'ları siler ama `.volumes/` klasörüne dokunmaz. Yığını yeniden başlattığınızda hesabınız ve verileriniz yerinde olur.

## Özet

- All-in-one imajı deneme içindir. Bileşenleri ayrı çalıştırmak, onları bağımsız yönetmeyi, büyütmeyi ve güvenli ayarlamayı sağlar.
- ClickStack beş parçadan oluşur: ClickHouse (veri), MongoDB (ayarlar), Collector (veri alımı), arayüz ve önündeki vekil.
- Gizli değerleri rastgele üretin, dosya izinleriyle koruyun ve kaynak kontrolüne koymayın.
- ClickHouse'ta Collector için yazma yetkili, arayüz için `readonly = 2` ile okuma yetkili ayrı kullanıcılar tanımlayın. Collector'ın sorunsuz çalışması için belgelerdeki yetkilere `ALTER SETTINGS` eklemek gerekti.
- Collector, hesap ve API anahtarı oluşana kadar OTLP portlarını açmaz. Anahtarsız istekler `401` alır.
- Docker'ın açtığı portlar sunucunun güvenlik duvarını aşabilir. Gerekmeyen portları açmayın, gerekirse `127.0.0.1`'e bağlayın.
- Sağlık kontrolleri, yeniden başlatma politikası ve log döndürme, sistemin kendi kendine ayakta kalmasını sağlar. Ayrık kurulum 3,5 saniyede, düzgünce kapandı.
- Güvenlik ayarlarını bir betikle sınayın: "Yaptım" değil, "denedim, reddedildi" deyin.

## Kendinizi sınayın

1. All-in-one imajını üretimde kullanmanın üç sakıncasını sayın.
2. Bir ekip arkadaşınız `.env` dosyasını Git deposuna eklemiş. Hangi değerler açığa çıktı ve şimdi ne yapmanız gerekir?
3. Arayüzün ClickHouse kullanıcısı için neden `readonly = 1` değil de `readonly = 2` kullanılıyor?
4. Sunucunuzda `ufw` ile yalnızca 22 ve 443 portlarına izin verdiniz. Compose dosyasında ClickHouse için `ports: - "8123:8123"` satırı var. ClickHouse'a internetten erişilebilir mi? Nasıl kontrol eder, nasıl düzeltirsiniz?
5. `dogrula.sh` betiğine bir satır daha eklemek isteseniz, hangi güvenlik iddiasını sınardınız?
