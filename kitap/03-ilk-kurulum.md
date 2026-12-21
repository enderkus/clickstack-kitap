# Bölüm 3 — İlk Kurulum: On Dakikada ClickStack

Kavramları konuştuk, parçaları tanıdık. Şimdi ClickStack'i kendi bilgisayarınızda çalıştırma zamanı. Bu bölümün sonunda çalışan bir ClickStack'iniz, bir kullanıcı hesabınız ve kendi elinizle gönderdiğiniz ilk log kaydınız olacak. O log'u hem arayüzde hem de doğrudan veritabanında göreceksiniz.

**Bu bölümde:**

- All-in-one imajını tek komutla çalıştırmayı ve komuttaki her parametrenin ne işe yaradığını,
- Container'ın hazır olup olmadığını anlamayı,
- İlk kullanıcı hesabını oluşturmayı ve arayüzde yolunuzu bulmayı,
- API anahtarını bulmayı ve `curl` ile ilk log'u göndermeyi,
- Bu log'u arayüzde ve ClickHouse'ta bulmayı,
- Container'ı durdurup yeniden başlatmayı ve verilerin korunduğunu görmeyi öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-03-ilk-kurulum/`

| Dosya | Ne yapar? |
|---|---|
| `baslat.sh` | ClickStack'i başlatır ve hazır olmasını bekler |
| `test-logu-gonder.sh` | Collector'a tek bir log kaydı gönderir |
| `clickhouse-sorgu.sh` | Gönderilen log'ları doğrudan ClickHouse'tan okur |
| `durdur.sh` | Container'ı durdurup siler, istenirse verileri de siler |

## 3.1 Hazırlık

İhtiyacınız olan tek şey Docker. Kurulu olup olmadığını ve sürümünü kontrol edin:

```bash
docker --version
docker compose version
```

```text
Docker version 29.9.2, build a82e528
Docker Compose version v5.6.1
```

Sizdeki sürümler farklı olabilir. Docker Engine 24 ve üzeri bu kitap için yeterlidir. Docker yoksa [Docker'ın resmî kurulum sayfasından](https://docs.docker.com/get-docker/) işletim sisteminize uygun sürümü kurun. Windows kullanıyorsanız betikleri **WSL 2** içinde çalıştırın.

Bilmeniz gereken birkaç rakam:

- **İndirme boyutu:** İmaj, sıkıştırılmış hâlde yaklaşık 540 MB (Intel/AMD işlemciler) ya da 505 MB (ARM, örneğin Apple Silicon). Diskte açılmış hâli yaklaşık 2,7 GB yer kaplar.
- **Bellek:** Bizim test makinemizde boştaki ClickStack yaklaşık 700 MB bellek kullandı. Docker Desktop kullanıyorsanız Docker'a en az 4 GB bellek ayrıldığından emin olun.
- **Portlar:** Bilgisayarınızda şu portların boş olması gerekir:

| Port | Kim kullanıyor? |
|---|---|
| 8080 | ClickStack arayüzü |
| 4317 | Collector, OTLP/gRPC |
| 4318 | Collector, OTLP/HTTP |
| 8123 | ClickHouse HTTP arayüzü |

## 3.2 ClickStack'i başlatmak

ClickStack'i başlatan komut şu:

```bash
mkdir -p .volumes/db .volumes/ch_data .volumes/ch_logs
docker network create clickstack-ag

docker run -d \
  --name clickstack \
  --network clickstack-ag \
  -p 127.0.0.1:8080:8080 \
  -p 127.0.0.1:4317:4317 \
  -p 127.0.0.1:4318:4318 \
  -p 127.0.0.1:8123:8123 \
  -v "$(pwd)/.volumes/db:/data/db" \
  -v "$(pwd)/.volumes/ch_data:/var/lib/clickhouse" \
  -v "$(pwd)/.volumes/ch_logs:/var/log/clickhouse-server" \
  clickhouse/clickstack-all-in-one:2.49.0
```

Satır satır inceleyelim:

| Parametre | Anlamı |
|---|---|
| `mkdir -p .volumes/...` | Verilerin saklanacağı üç klasörü, komutu çalıştırdığınız dizinde oluşturur. |
| `docker network create clickstack-ag` | `clickstack-ag` adında bir Docker ağı oluşturur. Bölüm 6'dan itibaren örnek uygulamalarımız ClickStack'e bu ağ üzerinden, `clickstack` adıyla ulaşacak. |
| `-d` | Container'ı arka planda (detached) çalıştırır, terminaliniz serbest kalır. |
| `--name clickstack` | Container'a bir ad verir. Sonraki komutlarda bu adla ona ulaşacağız. Aynı ağdaki diğer container'lar da onu bu adla bulur. |
| `--network clickstack-ag` | Container'ı az önce oluşturduğumuz ağa bağlar. |
| `-p 127.0.0.1:8080:8080` | Container'daki 8080 portunu bilgisayarınızın 8080 portuna bağlar, **yalnızca bu bilgisayardan** erişilebilir şekilde. Diğer üç `-p` satırı da aynı işi kendi portları için yapar. |
| `-v ".../db:/data/db"` | MongoDB'nin verisini (kullanıcılar, dashboard'lar) bilgisayarınızdaki klasörde saklar. |
| `-v ".../ch_data:/var/lib/clickhouse"` | ClickHouse'un verisini (log'lar, trace'ler, metrikler) saklar. |
| `-v ".../ch_logs:/var/log/clickhouse-server"` | ClickHouse'un kendi çalışma log'larını saklar. Sorun giderirken işe yarar. |
| `clickhouse/clickstack-all-in-one:2.49.0` | Çalıştırılacak imaj ve sürümü. |

İki parametreyi biraz daha açalım.

**`-v` neden önemli?** Container'ın içinde oluşan dosyalar, container silindiğinde kaybolur. `-v` (volume) parametresi container içindeki bir klasörü bilgisayarınızdaki bir klasöre bağlar. Böylece ClickStack'in verileri container'ın değil sizin diskinizde durur. Bölümün sonunda container'ı silip yeniden oluşturacağız ve verilerin yerinde durduğunu göreceğiz.

**`127.0.0.1` neden var?** ClickStack'in resmî başlangıç rehberinde portlar `-p 8080:8080` biçiminde, yani bütün ağ arayüzlerine açık olarak yayınlanıyor. Biz portları bilerek yalnızca `127.0.0.1` (bu bilgisayar) adresine bağladık.

> **Dikkat:** All-in-one imajının içindeki ClickHouse yapılandırmasında, parolası kullanıcı adıyla aynı olan `api` ve `worker` adlı iki kullanıcı tanımlı. Bu kullanıcıların her ağ adresinden bağlanmasına izin veriliyor. 8123 portunu bütün ağa açarsanız, bilgisayarınıza ağ üzerinden ulaşabilen herkes bu bilinen parolalarla verilerinizi okuyabilir. Bunu kendi kurulumumuzda doğruladık:
>
> ```bash
> curl -u api:api "http://localhost:8123/?query=SELECT%20currentUser()"
> ```
>
> ```text
> api
> ```
>
> Kendi bilgisayarınızda öğrenirken portları `127.0.0.1`'e bağlamak bu riski ortadan kaldırır. Gerçek bir sunucuda kurulumun nasıl güvenli hâle getirileceğini Bölüm 15 ve Bölüm 19'da ele alacağız.

### Betikle başlatmak

Aynı komut `ornekler/bolum-03-ilk-kurulum/baslat.sh` betiğinde hazır duruyor. Betik birkaç kolaylık daha ekler:

- Aynı adla bir container zaten varsa yenisini oluşturmaya çalışmaz, var olanı başlatır.
- `clickstack-ag` ağı yoksa oluşturur, varsa olanı kullanır.
- Arayüz hazır olana kadar bekler.
- Hesap oluşturulmuşsa Collector'ın da veri kabul etmeye başlamasını bekler. Bunun neden gerekli olduğunu 3.4'te göreceğiz.

Betiği açarsanız başında üç isteğe bağlı ayar göreceksiniz: `WEBHOOK_HOSTNAME_ALLOWLIST` (Bölüm 13), `API_PORTU` (Bölüm 18) ve `GUVENLI_KAPANIS` (Bölüm 19). Şimdilik hiçbirine gerek yok. Sırası gelince ne işe yaradıklarını anlatacağız.

```bash
cd ornekler/bolum-03-ilk-kurulum
./baslat.sh
```

```text
ClickStack 2.49.0 başlatıldı.
Arayüzün hazır olması bekleniyor... hazır: http://localhost:8080
Henüz hesap yok. Arayüzde hesap oluşturun; Collector ancak ondan sonra veri kabul eder.
```

İlk çalıştırmada Docker imajı indireceği için bu adım internet hızınıza bağlı olarak birkaç dakika sürebilir. Sonraki başlatmalar birkaç saniyede tamamlanır.

## 3.3 Hazır mı?

Container'ın çalıştığını `docker ps` ile görebilirsiniz:

```bash
docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}'
```

```text
NAMES        IMAGE                                     STATUS
clickstack   clickhouse/clickstack-all-in-one:2.49.0   Up 10 minutes (healthy)
```

Durum sütunundaki **`(healthy)`** ifadesine dikkat edin. İmajın içinde bir sağlık kontrolü (healthcheck) tanımlı. Docker belirli aralıklarla arayüzün `/api/health` adresini yokluyor ve cevap aldığında container'ı "sağlıklı" olarak işaretliyor. Container yeni başladığında burada `(health: starting)` yazar. `(healthy)` görene kadar arayüz açılmayabilir. Bizim test makinemizde bu süre on saniyeden kısaydı.

Container'ın açılış mesajlarını görmek için:

```bash
docker logs clickstack
```

```text
Send OpenTelemetry data via:
  http/protobuf: OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318
  gRPC: OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4317

Exporting data to ClickHouse:
  Endpoint: tcp://ch-server:9000?dial_timeout=10s
  Database: default

Waiting for ClickHouse to be ready...
ClickHouse is ready!

Visit the HyperDX UI at http://localhost:8080
```

Bu mesajlar özet bir harita gibidir. OTLP'nin iki adresi, Collector'ın verileri ClickHouse'un hangi veritabanına yazacağı (`default`) ve arayüzün adresi burada yazıyor. Bölüm 2'de söz ettiğimiz eski HyperDX adını da burada görüyorsunuz.

> **İpucu:** `docker logs -f clickstack` komutu log'ları canlı izler. Çıkmak için `Ctrl+C`'ye basın. Bu işlem container'ı durdurmaz.

## 3.4 İlk kullanıcı hesabı

Tarayıcınızda [http://localhost:8080](http://localhost:8080) adresini açın. Karşınıza **Setup ClickStack** ekranı gelecek:

![ClickStack kurulum ekranı: e-posta, parola ve parola tekrarı alanları](gorseller/bolum-03/01-kayit-ekrani.png)

Bu ekran yalnızca ilk açılışta görünür. Burada oluşturacağınız hesap, ClickStack'in ilk ve yönetici kullanıcısı olur. Arayüz bu kullanıcı için bir de **takım (team)** oluşturur. Sonradan eklenecek kullanıcılar kendileri kayıt olamaz, bu takıma davet edilir. Bunu denedik: İlk hesap oluşturulduktan sonra gönderilen ikinci bir kayıt isteği `409 teamAlreadyExists` hatasıyla reddedildi.

Parola kuralları ekranda yazıyor:

- 12 ile 72 karakter arasında olmalı,
- en az bir büyük harf,
- en az bir küçük harf,
- en az bir rakam,
- en az bir özel karakter içermeli.

Bu kitaptaki örneklerde e-posta olarak `admin@example.com`, parola olarak `Kitap-Sifre-2026!` kullandık. Kendi bilgisayarınızda öğrenirken siz de aynısını kullanabilirsiniz, ama gerçek bir kurulumda elbette kendinize ait güçlü bir parola seçin.

![Kayıt formu doldurulmuş hâlde](gorseller/bolum-03/02-kayit-dolu.png)

**Create** düğmesine bastığınızda hesap oluşturulur ve arayüz sizi doğrudan arama ekranına götürür.

> **Perde arkası:** Hesap oluşturmak yalnızca bir kullanıcı kaydı değildir. Arayüz bu sırada takımı ve takımın ingestion API anahtarını üretir. Collector da yapılandırmasını OpAMP üzerinden bu anahtarla birlikte alır. Bunun pratik bir sonucu var: **Hesap oluşturulmadan önce Collector hiç veri kabul etmez.** Kendi denemelerimizde, hesap oluşturulmadan önce 4318 portuna gelen bağlantılar kesildi. Hesap oluşturulduktan sonra Collector'ın veri kabul etmeye başlaması altı ayrı denemede 5 ile 30 saniye arasında sürdü. Container'ın `(healthy)` görünmesi yalnızca arayüzün hazır olduğunu gösterir, Collector'ın değil. API anahtarını kopyalayıp terminale yapıştırana kadar bu süre genellikle dolmuş olur.

## 3.5 Arayüze ilk bakış

![ClickStack arayüzü, ilk açılışta Search ekranı](gorseller/bolum-03/03-ilk-ekran-search.png)

İlk açılışta ekranın boş olması normal, çünkü henüz hiç veri göndermedik. Ekranı soldan sağa tanıyalım.

**Sol menü** bütün ana ekranlara açılır. Her birini ilerideki bölümlerde ayrıntılı işleyeceğiz:

| Menü | Ne işe yarar? | Bölüm |
|---|---|---|
| **Search** | Log ve trace'lerde arama | 10 |
| **Saved searches** | Kaydedilmiş aramalar | 10 |
| **Chart explorer** | Grafik oluşturma ve metrik inceleme | 12 |
| **Alerts** | Alarmlar | 13 |
| **Client sessions** | Oturum kayıtları (session replay) | 14 |
| **Service map** | Servisler arası bağımlılık haritası | 11 |
| **Dashboards** | Dashboard'lar | 12 |
| **Team settings** | Veri kaynakları, kullanıcılar, API anahtarları, webhook'lar | 3, 13, 18 |

**Arama ekranının üst kısmında** soldan sağa şunlar var:

- **Kaynak seçici** (şu an **Logs** yazıyor): Hangi veri türünde arama yaptığınızı belirler.
- **Arama kutusu** ve solundaki **Lucene** seçicisi: Aramayı Lucene sözdizimiyle ya da SQL ile yazmanızı sağlar.
- **Zaman aralığı** (şu an **Live Tail** yazıyor): Varsayılan olarak son 15 dakikayı gösterir ve yeni gelen kayıtları canlı olarak ekler.
- **Run**: Aramayı çalıştırır.

**Sol alttaki kontrol listesi** (**Set up ClickHouse 2/3**) ilk iki adımın, yani ClickHouse'a bağlanmanın ve veri kaynaklarını oluşturmanın kendiliğinden tamamlandığını gösteriyor. Üçüncü adım **Add data**, yani veri göndermek. Şimdi onu yapacağız.

### Otomatik oluşan veri kaynakları

Hesap oluşturulurken arayüz, içerideki ClickHouse'a bağlandı ve dört **veri kaynağı (source)** tanımladı. Bunları **Team settings → Sources** altında görebilirsiniz:

![Team settings, Sources sekmesi: Logs, Traces, Metrics ve Sessions kaynakları](gorseller/bolum-03/07-team-settings-sources.png)

| Kaynak | ClickHouse tablosu |
|---|---|
| Logs | `default.otel_logs` |
| Traces | `default.otel_traces` |
| Metrics | `default` veritabanındaki `otel_metrics_*` tabloları |
| Sessions | `default.hyperdx_sessions` |

Kaynak, arayüze "Bu türdeki veriyi şu tabloda bul" diyen bir tanımdır. Arama ekranının sol üstündeki kaynak seçici bu listeden beslenir. Bölüm 5'te bu tabloların içine bakacağız.

## 3.6 API anahtarını bulmak

Bölüm 2'de Collector'ın API anahtarı olmayan istekleri reddettiğini söylemiştik. Veri gönderebilmek için önce bu anahtarı almamız gerekiyor.

Sol alttaki kontrol listesinde **Add data**'ya tıklayın. **Start Sending Telemetry** penceresi açılır:

![Start Sending Telemetry penceresi: Ingestion API Key ve kurulum rehberleri](gorseller/bolum-03/04-add-data-api-anahtari.png)

En üstte **Your Ingestion API Key** satırı var. **Copy** düğmesiyle anahtarı kopyalayın. Ekran görüntüsünde anahtarı bulanıklaştırdık. Sizin anahtarınız `2a7397b3-1339-4610-b9e7-8598068fa213` gibi, tirelerle ayrılmış 36 karakterlik bir değer olacak.

Pencerenin geri kalanında farklı diller ve platformlar için kurulum rehberlerine bağlantılar var. Bunları Kısım II'de adım adım uygulayacağız.

Aynı anahtar **Team settings → API keys** sayfasında da bulunur:

![Team settings, API keys sayfası: Ingestion API key, Personal access key ve Organization API keys](gorseller/bolum-03/08-team-settings-api-keys.png)

Bu sayfada üç tür anahtar göreceksiniz. Karıştırılmamaları önemli:

| Anahtar | Ne için kullanılır? |
|---|---|
| **Ingestion API key** | Collector'a ve SDK'lara veri göndermek için. Bu bölümde kullanacağımız anahtar bu. |
| **Personal access key** | Sizin adınıza REST API'yi, MCP sunucusunu ve Terraform'u kullanmak için (Bölüm 18). |
| **Organization API keys** | Bir kişiye değil takıma ait, CI ve otomasyon için oluşturulan anahtarlar (Bölüm 18). |

Anahtarlar burada maskeli görünür. Göz simgesine tıklayarak açabilir, **Rotate key** ile yenisini üretebilirsiniz. Anahtarı yenilerseniz eski anahtarla veri gönderen her şey `401` almaya başlar.

> **Not:** Yeni anahtar Collector'a hemen ulaşmaz. Collector yapılandırmasını OpAMP üzerinden arayüzden aldığı için kısa bir geçiş süresi olur. Bizim testimizde anahtarı yeniledikten sonra yaklaşık 20 saniye boyunca eski anahtar kabul edilmeye devam etti, yeni anahtar ise reddedildi. Sonrasında durum tersine döndü. Üretimde anahtar yenilerken bu geçiş süresini hesaba katın.

## 3.7 İlk log'umuzu gönderelim

Anahtarı kopyaladıktan sonra terminalde bir ortam değişkenine atayın. Kendi anahtarınızı yazmayı unutmayın:

```bash
export CLICKSTACK_API_KEY=2a7397b3-1339-4610-b9e7-8598068fa213
```

Şimdi Collector'ın HTTP adresine bir log kaydı göndereceğiz. `test-logu-gonder.sh` betiğinin içeriği şöyle:

```bash
SIMDI_NANO="$(date +%s)000000000"   # Unix zamanı, nanosaniye cinsinden

curl -sS -i "http://localhost:4318/v1/logs" \
  -H "Content-Type: application/json" \
  -H "authorization: ${CLICKSTACK_API_KEY}" \
  --data-binary @- <<JSON
{
  "resourceLogs": [{
    "resource": {
      "attributes": [
        { "key": "service.name", "value": { "stringValue": "ilk-servisim" } }
      ]
    },
    "scopeLogs": [{
      "scope": { "name": "elle-gonderim" },
      "logRecords": [{
        "timeUnixNano": "${SIMDI_NANO}",
        "severityText": "INFO",
        "body": { "stringValue": "${MESAJ}" }
      }]
    }]
  }]
}
JSON
```

İç içe geçmiş bu JSON yapısı ilk bakışta kalabalık görünebilir. Bölüm 4'te bu yapıyı ayrıntılı inceleyeceğiz. Şimdilik üç şeyi bilmeniz yeterli:

- `http://localhost:4318/v1/logs`: Collector'ın log'ları kabul ettiği HTTP adresi.
- `authorization` başlığı: API anahtarımız. Başına `Bearer` gibi bir ön ek **eklenmez**, anahtar olduğu gibi yazılır.
- `service.name`: Log'u hangi servisin ürettiği. Arayüzde bu adla filtreleyeceğiz.

Betiği çalıştırın:

```bash
./test-logu-gonder.sh
```

```text
HTTP/1.1 200 OK
Content-Type: application/json
Vary: Origin
Date: Sun, 20 Dec 2026 22:06:55 GMT
Content-Length: 21

{"partialSuccess":{}}
```

`200 OK` cevabı, Collector'ın kaydı kabul ettiğini gösterir. Gövdedeki `{"partialSuccess":{}}` OTLP protokolünün standart cevabıdır. İçinin boş olması, gönderilen kayıtların hiçbirinin reddedilmediği anlamına gelir.

Betiğe isteğe bağlı olarak kendi mesajınızı da verebilirsiniz. İki log daha gönderelim:

```bash
./test-logu-gonder.sh "Merhaba ClickStack! Bu ikinci mesajım."
./test-logu-gonder.sh "Üçüncü mesaj: Türkçe karakterler çalışıyor mu? ğüşıöç"
```

### Anahtar olmadan denersek?

Bölüm 2'de anlattığımız korumayı test edelim. Bu kez yanlış bir anahtar verelim:

```bash
CLICKSTACK_API_KEY=yanlis-anahtar ./test-logu-gonder.sh | head -1
```

```text
HTTP/1.1 401 Unauthorized
```

Collector isteği reddetti. Anahtar hiç gönderilmediğinde de aynı cevap döner. Bu koruma sayesinde Collector'ınıza ulaşabilen herhangi biri, sizin veritabanınıza rastgele veri yazamaz.

## 3.8 Log'u arayüzde bulmak

Arayüzde **Search** ekranına dönün. Arama kutusuna tırnak işaretleriyle birlikte şunu yazın ve **Run**'a basın:

```text
"Merhaba ClickStack"
```

![Arama sonucu: iki log kaydı listeleniyor](gorseller/bolum-03/05-arama-sonucu.png)

İki kayıt bulundu. Tırnak işaretleri, kelimelerin bu sırayla ve yan yana geçtiği kayıtları arar. Üçüncü mesajımız bu ifadeyi içermediği için listede yok.

Ekranda dikkat edilecek birkaç şey var:

- Sonuç listesinin üstündeki çubuk grafik, kayıtların zamana göre dağılımını gösterir. İki kaydımız aynı saniyede gönderildiği için tek bir çubuk görünüyor.
- Sol taraftaki **Filters** panelinde **ServiceName** altında `ilk-servisim` değeri belirdi. Buradaki değerlere tıklayarak arama yazmadan filtre uygulayabilirsiniz.
- Sol alttaki kontrol listesi değişti. Artık **Get started with ClickStack** başlığı altında keşif, dashboard, alarm ve MCP adımlarını öneriyor.

Bir satıra tıkladığınızda o kaydın ayrıntıları sağ tarafta açılır:

![Log ayrıntı paneli: Body, ServiceName, SeverityText ve Resource Attributes](gorseller/bolum-03/06-log-ayrintisi.png)

Panelde gönderdiğimiz her şeyi görebilirsiniz: **Body** alanında mesajımız, **Top Level Attributes** altında `ScopeName`, `ServiceName` ve `SeverityText`, **Resource Attributes** altında da `service.name: ilk-servisim`.

Küçük ama dikkat çekici bir ayrıntı: Biz seviyeyi `INFO` olarak gönderdik, ama burada `info` yazıyor. ClickStack'in Collector'ı seviye metnini küçük harfe çeviriyor. Arama yaparken bunu bilmekte fayda var.

## 3.9 Perde arkası: Log'u ClickHouse'ta bulmak

Arayüzde gördüğünüz her şey, ClickHouse'taki bir tablodan geliyor. Aynı log'ları doğrudan veritabanından okuyalım. `clickhouse-sorgu.sh` betiği, container'ın içindeki `clickhouse-client` aracıyla şu sorguyu çalıştırır:

```bash
docker exec clickstack clickhouse-client --query "
  SELECT Timestamp, ServiceName, SeverityText, Body
  FROM otel_logs
  WHERE ServiceName = 'ilk-servisim'
  ORDER BY Timestamp DESC
  LIMIT 10
  FORMAT PrettyCompact"
```

```bash
./clickhouse-sorgu.sh
```

```text
   ┌─────────────────────Timestamp─┬─ServiceName──┬─SeverityText─┬─Body──────────────────────────────────────────────────┐
1. │ 2026-12-20 22:07:06.000000000 │ ilk-servisim │ info         │ Üçüncü mesaj: Türkçe karakterler çalışıyor mu? ğüşıöç │
2. │ 2026-12-20 22:06:55.000000000 │ ilk-servisim │ info         │ Merhaba ClickStack!                                   │
3. │ 2026-12-20 22:06:55.000000000 │ ilk-servisim │ info         │ Merhaba ClickStack! Bu ikinci mesajım.                │
   └───────────────────────────────┴──────────────┴──────────────┴───────────────────────────────────────────────────────┘
```

Üç log da `otel_logs` tablosunda. Türkçe karakterler bozulmadan saklanmış, seviye de burada küçük harfle duruyor. Zaman damgaları UTC'dir. Arayüz bunları tarayıcınızın saat dilimine çevirerek gösterir.

Bu küçük deney, ClickStack'in en önemli özelliklerinden birini gösteriyor: Arayüzün arkasında sıradan bir SQL tablosu var. Arayüz yetmediği anda doğrudan bu tabloya inebilirsiniz.

> **Not:** Bir log'u gönderdikten hemen sonra sorgularsanız onu göremeyebilirsiniz. Collector, ClickHouse'a verimli yazmak için kayıtları kısa bir süre biriktirip toplu gönderir. Birkaç saniye bekleyip tekrar deneyin.

## 3.10 Durdurmak, yeniden başlatmak, silmek

ClickStack'le işiniz bittiğinde container'ı durdurabilirsiniz:

```bash
docker stop clickstack      # durdurur
docker start clickstack     # kaldığı yerden başlatır
```

Container'ı tamamen silmek için `durdur.sh` betiğini kullanın:

```bash
./durdur.sh
```

```text
Container silindi.
```

Peki veriler ne oldu? Container'ı silmemize rağmen `.volumes/` klasörü yerinde duruyor. Tekrar başlatıp kontrol edelim:

```bash
./baslat.sh
./clickhouse-sorgu.sh
```

```text
ClickStack 2.49.0 başlatıldı.
Arayüzün hazır olması bekleniyor... hazır: http://localhost:8080
Collector'ın hazır olması bekleniyor...... hazır: http://localhost:4318 (OTLP/HTTP), localhost:4317 (OTLP/gRPC)
   ┌─────────────────────Timestamp─┬─ServiceName──┬─SeverityText─┬─Body──────────────────────────────────────────────────┐
1. │ 2026-12-20 22:07:06.000000000 │ ilk-servisim │ info         │ Üçüncü mesaj: Türkçe karakterler çalışıyor mu? ğüşıöç │
2. │ 2026-12-20 22:06:55.000000000 │ ilk-servisim │ info         │ Merhaba ClickStack!                                   │
3. │ 2026-12-20 22:06:55.000000000 │ ilk-servisim │ info         │ Merhaba ClickStack! Bu ikinci mesajım.                │
   └───────────────────────────────┴──────────────┴──────────────┴───────────────────────────────────────────────────────┘
```

Log'lar yerinde. Bu kez betik Collector'ı da bekledi. Container her yeniden oluşturulduğunda Collector yapılandırmasını arayüzden yeniden alır ve bizim denemelerimizde arayüz hazır olduktan sonra birkaç saniye daha bağlantı kabul etmedi. Betik bu süreyi sizin yerinize bekler.

Tarayıcıda arayüzü açtığınızda bu kez kayıt ekranı yerine giriş (**login**) ekranı gelecek, çünkü kullanıcı hesabınız da MongoDB'nin `.volumes/db` klasöründe korundu. API anahtarınız da değişmedi.

Her şeyi sıfırlayıp en baştan başlamak isterseniz verileri de silebilirsiniz:

```bash
./durdur.sh --verileri-sil
```

```text
Container silindi.
.volumes/ silindi. Bir sonraki başlatmada her şey sıfırdan kurulur (hesap dahil).
```

> **Dikkat:** `--verileri-sil` bütün log'larınızı, kullanıcı hesabınızı ve dashboard'larınızı geri dönüşü olmayacak şekilde siler. `.volumes/` içindeki dosyalar container içindeki kullanıcılara ait olduğundan normal `rm` komutuyla silinemeyebilir. Betik bu yüzden silme işlemini küçük bir yardımcı container'a yaptırır.

> **İpucu:** Sonraki bölümlerde bu kurulumu kullanmaya devam edeceğiz. Bölüm 4'e geçmeden ClickStack'i silmeyin, durdurduysanız `./baslat.sh` ile yeniden başlatın.

## 3.11 Sık karşılaşılan sorunlar

**"port is already allocated" hatası**

```text
docker: Error response from daemon: ... Bind for 127.0.0.1:8080 failed: port is already allocated
```

Portlardan biri bilgisayarınızda başka bir program tarafından kullanılıyor. Hangi programın kullandığını Linux'ta `sudo ss -ltnp | grep 8080`, macOS'ta `lsof -i :8080` ile bulabilirsiniz. O programı durdurun ya da komuttaki port eşlemesinin **sol tarafını** değiştirin. Örneğin `-p 127.0.0.1:8081:8080` yazarsanız arayüze `http://localhost:8081` adresinden ulaşırsınız.

> **Not:** Arayüzün portunu değiştirmek, OTLP portlarını değiştirmek kadar basit değildir. Resmî belgelere göre 8080 dışında bir port kullanmak için ek ortam değişkenleri tanımlamak gerekir. Bu kitapta varsayılan portlarla ilerliyoruz.

**"The container name "/clickstack" is already in use" hatası**

`docker run` komutunu ikinci kez çalıştırdınız ve aynı adla bir container zaten var. `docker start clickstack` ile mevcut container'ı başlatın ya da `docker rm -f clickstack` ile silip yeniden oluşturun. `baslat.sh` bu durumu kendisi ele alır.

**`curl: (56) Recv failure: Connection reset by peer`**

Collector henüz veri kabul etmiyor. İki olası sebep var: Ya henüz arayüzde hesap oluşturmadınız ya da hesabı birkaç saniye önce oluşturdunuz ve Collector yeni yapılandırmasıyla yeniden başlıyor. Hesabınız varsa yarım dakika bekleyip tekrar deneyin.

**`401 Unauthorized`**

API anahtarı eksik ya da yanlış. `echo $CLICKSTACK_API_KEY` ile değişkenin dolu olduğunu kontrol edin. Yeni bir terminal açtıysanız `export` komutunu tekrar çalıştırmanız gerekir. Anahtarı yenilediyseniz (**Rotate key**) yeni anahtarı kullanın.

**Container `healthy` olmuyor**

`docker logs clickstack` ile açılış mesajlarına bakın. Hata mesajı yoksa container'ın bellek sıkıntısı nedeniyle kapatılıp kapatılmadığını kontrol edin:

```bash
docker inspect -f '{{.State.Status}} OOMKilled={{.State.OOMKilled}}' clickstack
```

`OOMKilled=true` görüyorsanız Docker'a ayrılan bellek yetmemiş demektir. Docker Desktop kullanıyorsanız ayarlardan belleği artırın. Bizim testimizde ClickStack 1 GB bellek sınırıyla da açıldı ve boşta yaklaşık 470 MB kullandı. Ama veri geldikçe ve sorgular çalıştıkça ihtiyaç artar. Rahat bir deneyim için Docker'a en az 4 GB ayırmanızı öneririz.

**Arayüze başka bir bilgisayardan erişemiyorum**

Bu beklenen davranış. Portları `127.0.0.1`'e bağladığımız için ClickStack'e yalnızca kendi bilgisayarınızdan erişilebilir. Bu, öğrenme ortamı için bilinçli bir güvenlik tercihi.

## Özet

- ClickStack, `clickhouse/clickstack-all-in-one` imajıyla tek bir `docker run` komutuyla başlatılır. `-v` parametreleri verilerin container silindiğinde kaybolmamasını sağlar.
- Portları `127.0.0.1`'e bağlamak, all-in-one imajındaki bilinen parolalı ClickHouse kullanıcılarının ağa açılmasını önler.
- Container'ın hazır olduğunu `docker ps` çıktısındaki `(healthy)` ifadesinden anlarız.
- İlk kayıt olan kullanıcı takımın yöneticisi olur. Sonraki kullanıcılar davetle eklenir.
- Hesap oluşturulduğunda Logs, Traces, Metrics ve Sessions kaynakları otomatik tanımlanır.
- Veri göndermek için **Ingestion API key** gerekir. Anahtar `authorization` başlığında, ön eksiz gönderilir. Anahtarsız istekler `401` alır.
- Gönderdiğimiz log hem arayüzde hem de ClickHouse'taki `otel_logs` tablosunda görünür. Collector seviye metnini küçük harfe çevirir.

## Kendinizi sınayın

1. `docker run` komutundaki `-v` parametrelerini kaldırırsanız, container'ı silip yeniden oluşturduğunuzda ne kaybedersiniz?
2. Portları `-p 8123:8123` yerine `-p 127.0.0.1:8123:8123` biçiminde yayınlamanın sebebi nedir?
3. **Ingestion API key** ile **Personal access key** arasındaki fark nedir?
4. Collector'a gönderdiğiniz bir log `200 OK` aldı ama arama ekranında hemen görünmedi. Bunun en olası sebebi nedir?
5. `severityText` alanını `WARN` olarak gönderirseniz, bu değer `otel_logs` tablosunda nasıl görünür?
