# Bölüm 2 — ClickStack ile Tanışma

Önceki bölümde gözlemlenebilirliğin neye ihtiyaç duyduğunu konuştuk: dört tür sinyali toplamak, bunları birbirine bağlamak ve üzerinde hızlıca soru sorabilmek. Bu bölümde bu ihtiyaçları karşılayan platformu, yani ClickStack'i tanıyacağız: nereden geldiğini, hangi parçalardan oluştuğunu, bu parçaların nasıl konuştuğunu ve hangi biçimlerde kurulabildiğini.

**Bu bölümde:**

- ClickStack'in kısa tarihçesini ve HyperDX ile ilişkisini,
- Dört bileşeni (ClickHouse, ClickStack arayüzü, OpenTelemetry Collector, MongoDB) ve aralarındaki veri akışını,
- Açık kaynak ClickStack ile ClickHouse Cloud'daki **ClickHouse Observability** arasındaki farkı,
- Altı kurulum seçeneğini ve hangisinin ne zaman uygun olduğunu,
- ClickStack'in güçlü yanlarını ve sınırlarını öğreneceksiniz.

## 2.1 Kısa bir tarihçe

ClickStack'in arayüzü, **HyperDX** adlı bir projeden gelir. HyperDX 2023'te açık kaynak olarak yayımlandı ve baştan ClickHouse üzerine kurulmuş bir gözlemlenebilirlik arayüzü olarak geliştirildi. ClickHouse şirketi Mart 2025'te HyperDX'i satın aldığını duyurdu. Proje o tarihten sonra ClickHouse, OpenTelemetry Collector ve HyperDX arayüzünü bir araya getiren **ClickStack** adıyla sunulmaya başlandı.

HyperDX adı bugün resmî belgelerde **ClickStack UI** (ClickStack arayüzü) olarak geçiyor. Ancak eski ad hâlâ birçok yerde karşınıza çıkacak. Yapılandırma değişkenleri `HYPERDX_` ile başlıyor, container açılırken "Visit the HyperDX UI" yazıyor, kaynak kodun bir kısmı da hâlâ bu adı taşıyor. Bunlar aynı şeyin eski ve yeni adlarıdır. Bu kitapta **ClickStack arayüzü** ya da kısaca **arayüz** diyeceğiz.

## 2.2 Dört bileşen

ClickStack dört bileşenden oluşur. Her birinin tek bir görevi vardır.

| Bileşen | Görevi | Lisans |
|---|---|---|
| **ClickHouse** | Bütün telemetri verisini (log, trace, metrik, oturum) saklar ve sorgular. | Apache 2.0 |
| **OpenTelemetry Collector** | Uygulamalardan ve sunuculardan gelen veriyi karşılar, toplu hâlde ClickHouse'a yazar. | Apache 2.0 |
| **ClickStack arayüzü** | Arama, trace inceleme, dashboard, alarm ve oturum kaydı ekranlarını sunar. | MIT |
| **MongoDB** | Arayüzün kendi durumunu saklar: kullanıcılar, dashboard'lar, kayıtlı aramalar, alarmlar. | — |

Burada önemli bir ayrım var: **Telemetri verisi ClickHouse'ta, uygulama durumu MongoDB'de durur.** Bir log satırı ya da bir trace hiçbir zaman MongoDB'ye yazılmaz. MongoDB yalnızca "admin@example.com kullanıcısının oluşturduğu 'Ödeme hataları' dashboard'u şu grafiklerden oluşur" gibi bilgileri tutar. Bu ayrım yedekleme ve ölçekleme konuşurken önem kazanacak.

### Veri nasıl akar?

```mermaid
flowchart LR
    APP["Uygulamalar<br/>(OpenTelemetry SDK)"] -- "OTLP<br/>4317 / 4318" --> COL
    AJAN["Sunucular<br/>(ajan Collector)"] -- "OTLP" --> COL
    COL["OpenTelemetry Collector"] -- "toplu INSERT" --> CH[("ClickHouse")]
    UI["ClickStack arayüzü<br/>8080"] -- "SQL sorguları" --> CH
    UI -- "kullanıcılar, dashboard'lar,<br/>alarmlar" --> MDB[("MongoDB")]
    UI -. "OpAMP 4320:<br/>yapılandırma ve API anahtarı" .-> COL
    SIZ(("Siz")) -- "tarayıcı" --> UI
```

Akışı adım adım izleyelim:

1. Uygulamalarınız, içlerine eklenen **OpenTelemetry SDK** sayesinde trace, log ve metrik üretir. Sunucularınızda çalışan bir **ajan Collector** da disk, bellek ve log dosyası gibi altyapı verilerini toplar.
2. Hepsi bu veriyi **OTLP** protokolüyle ClickStack'in Collector'ına gönderir. OTLP iki yolla konuşur: gRPC (port **4317**) ve HTTP (port **4318**).
3. Collector gelen veriyi biriktirir ve büyük gruplar hâlinde ClickHouse'a yazar. ClickHouse, satır satır değil toplu yazıldığında çok daha verimli çalışır. Bu yüzden gönderdiğiniz bir log'un arayüzde görünmesi birkaç saniye sürebilir.
4. Siz tarayıcıdan arayüze (port **8080**) bağlanırsınız. Arayüz, yaptığınız her aramayı ve çizdiğiniz her grafiği bir SQL sorgusuna çevirip ClickHouse'a sorar.

Şemada kesikli çizgiyle gösterilen bağlantı, ilk bakışta göze çarpmayan ama önemli bir ayrıntıdır.

### OpAMP: Arayüz, Collector'ı yönetir

ClickStack'in Collector'ı, yapılandırmasını kendi dosyasından değil arayüzden alır. Bunun için **OpAMP (Open Agent Management Protocol)** adlı bir OpenTelemetry protokolü kullanılır. Collector açılırken arayüze (port **4320**) bağlanır ve "Benim yapılandırmam ne olmalı?" diye sorar. Arayüz de ona gerekli yapılandırmayı ve **ingestion API anahtarını** gönderir.

Bu sayede Collector'a gelen her istekte API anahtarı kontrol edilir. Anahtarı olmayan ya da yanlış anahtar gönderen istekler reddedilir. Bölüm 3'te bunu kendimiz deneyip `401 Unauthorized` cevabını göreceğiz.

> **Perde arkası:** All-in-one container'ının içine baktığımızda, Collector'ın `opampsupervisor` adlı bir yönetici süreç tarafından başlatıldığını görürüz. Bu süreç `http://127.0.0.1:4320/v1/opamp` adresine bağlanır, arayüzden aldığı yapılandırmayı `effective.yaml` adlı bir dosyaya yazar ve Collector'ı bu dosyayla çalıştırır. Yapılandırmada API anahtarını denetleyen `bearertokenauth` adlı bir bileşen bulunur. Bölüm 15'te bu yapıyı ayrıntılı inceleyeceğiz.

### All-in-one container'ının içi

Bölüm 3'te kuracağımız **all-in-one** imajı, dört bileşeni tek bir container'da çalıştırır. Container çalışırken içindeki süreçleri listelediğimizde şunları görürüz (çıktı sadeleştirildi):

```text
clickhouse-server --config-file=/etc/clickhouse-server/config.xml
mongod --quiet --dbpath /data/db
/usr/local/bin/opampsupervisor --config /etc/otel/supervisor-data/supervisor-runtime.yaml
/otelcontribcol --config /etc/otel/supervisor-data/effective.yaml
node .../packages/api/build/index.js                      ← arayüzün API'si (port 8000)
next-server                                               ← arayüzün web uygulaması (port 8080)
node .../packages/api/build/tasks/index.js check-alerts   ← alarmları düzenli kontrol eden görev
```

Dört bileşenin hepsi burada: ClickHouse, MongoDB, Collector (yöneticisiyle birlikte) ve arayüz. Arayüzün kendisi de üç parçadan oluşuyor: bir API sunucusu, bir web uygulaması ve alarmları belirli aralıklarla kontrol eden bir arka plan görevi.

## 2.3 ClickStack ve ClickHouse Observability

ClickStack'i araştırırken iki ad göreceksiniz: **ClickStack** ve **ClickHouse Observability**. Bunlar aynı şey değildir.

- **ClickStack (açık kaynak):** Bu kitabın konusu. Bütün bileşenleri kendiniz kurar ve işletirsiniz. Kendi bilgisayarınızda, kendi sunucunuzda ya da kendi Kubernetes kümenizde çalışır. Ücretsizdir.
- **ClickHouse Observability:** ClickHouse şirketinin, ClickHouse Cloud üzerinde sunduğu ticari üründür. Açık kaynak ClickStack'in üzerine kuruludur ve aynı arayüz deneyimini sunar. Ancak veritabanını ve arayüzü ClickHouse barındırır.

ClickHouse Observability'nin de iki türü vardır:

| | Tam yönetilen (fully managed) | Kendi yönetimli (self-managed) | Açık kaynak ClickStack |
|---|---|---|---|
| Veritabanı ve arayüzü kim barındırır? | ClickHouse | ClickHouse | Siz |
| Veri alım altyapısını kim işletir? | ClickHouse | Siz | Siz |
| Şema, kaynak boyutlandırma, performans ayarları | ClickHouse | Siz | Siz |
| Ücret | Var | Var | Yok |

Belgelere göre, açık kaynak sürümde bulunmayan bazı özellikler yalnızca ClickHouse Observability'de sunuluyor. Örneğin sabit eşik yerine olağan dışı değişimi yakalayan **anomali tespiti (anomaly detection)** alarmları Cloud'a özgüdür. Ayrıca tam yönetilen sürüm, belgelerin yazıldığı tarihte **beta** aşamasındaydı.

Bu kitapta öğrendiğiniz her şey ClickHouse Observability'de de geçerli olacak. Arayüz aynı, sorgular aynı, OpenTelemetry aynı. Fark, altyapıyı kimin işlettiğindedir.

## 2.4 Kurulum seçenekleri

Açık kaynak ClickStack altı farklı biçimde kurulabilir. Resmî belgelerdeki karşılaştırmayı sadeleştirerek aktarıyoruz:

| Seçenek | Ne içerir? | Uygun olduğu durum | Sınırı |
|---|---|---|---|
| **All-in-one** | Dört bileşen tek bir container'da | Öğrenme, deneme, demo | Üretim için önerilmez |
| **Docker Compose** | Her bileşen ayrı bir container'da | Yerel test; yedeklilik gerekmeyen tek sunuculu üretim | Hata toleransı yok |
| **Helm** | Kubernetes için resmî Helm chart'ı | Kubernetes üzerinde üretim | Kubernetes bilgisi gerektirir |
| **Yalnızca arayüz** | Sadece ClickStack arayüzü | Zaten ClickHouse ve kendi veri akışı olanlar | ClickHouse'u ve veri alımını siz yönetirsiniz |
| **Local mode** | Kimlik doğrulaması kapalı arayüz | Hızlı deneme, hata ayıklama | Kimlik doğrulaması, kalıcılık ve alarm yok |
| **ClickHouse'a gömülü** | ClickHouse sunucusunun içinde gelen arayüz | Mevcut ClickHouse verisine hızlıca bakmak | Alarm, kalıcı dashboard ve olay desenleri yok |

Kitabın yol haritası bu tabloyu izliyor:

- **Bölüm 3–14:** All-in-one imajıyla öğreneceğiz. Tek komutla kalkar ve bütün özellikleri içerir.
- **Bölüm 15:** Docker Compose ile bileşenleri ayıracak ve tek sunucuda kalıcı bir kurulum yapacağız.
- **Bölüm 17:** Helm ile Kubernetes'e kuracağız.

> **Dikkat:** All-in-one imajı öğrenmek için idealdir ama üretim için tasarlanmamıştır. Bütün bileşenler aynı container'da çalıştığından birbirleriyle işlemci ve bellek için yarışırlar ve ayrı ayrı ölçeklenemezler. Üretime geçmeden önce Bölüm 15 ve Bölüm 19'u okuyun.

## 2.5 Güçlü yanlar ve sınırlar

Bir aracı doğru kullanmak için neyi iyi yaptığını da, neyi yapmadığını da bilmek gerekir.

**Güçlü yanları:**

- **Dört sinyal, tek yer.** Log, trace, metrik ve oturum kaydı aynı veritabanında ve aynı arayüzde birbirine bağlı durur.
- **OpenTelemetry'ye doğal destek.** Veri, endüstri standardı OpenTelemetry ile gelir. Belirli bir üreticiye bağımlı kalmazsınız. Yarın başka bir platforma geçmek isterseniz uygulamalarınızdaki enstrümantasyon aynı kalır.
- **SQL'e her an inebilirsiniz.** Arayüzün sunduğu arama ve grafikler yetmediğinde aynı veriyi doğrudan SQL ile sorgulayabilirsiniz.
- **Esnek şema.** Arayüz, ClickStack'in kendi tablolarına bağımlı değildir. Mevcut ClickHouse tablolarınızı da kaynak olarak tanımlayabilirsiniz.
- **Açık kaynak.** Bütün bileşenler açık kaynaktır ve istediğiniz yerde çalışır.

**Sınırları** (resmî SSS sayfasında belirtildiği hâliyle):

- **Alarmlar sabit eşiklidir.** "Sayı 50'yi geçerse" türünde alarmlar kurulur. Birden fazla koşulu birleştiren alarmlar ve metrikler üzerinde özel SQL sorgusuna dayalı alarmlar desteklenmez.
- **Metrik keşfi sınırlıdır.** Log'lar için kullanılan arama ekranı gibi metrikleri aramaya ve gezmeye ayrılmış bir sayfa henüz yoktur. Metrikler grafik oluşturucu üzerinden seçilir.
- **İşletme sorumluluğu sizdedir.** Açık kaynak sürümde ClickHouse'un disk yönetimi, yedekleme, güncelleme ve kaynak planlaması sizin işinizdir.

Bu sınırların hiçbiri ClickStack'i kullanmamak için bir sebep değildir. Ama bir aracı seçerken ve ekibinize anlatırken bunları bilmek, ileride hayal kırıklığı yaşamamanızı sağlar.

## 2.6 Bu kitapta kullanılan sürümler

Gözlemlenebilirlik araçları hızlı gelişiyor. ClickStack arayüzü Eylül ile Aralık 2026 arasında 2.38'den 2.49'a geldi, yani üç buçuk ayda on bir yeni sürüm çıktı. Kitaptaki örneklerin sizde de aynı sonucu vermesi için bütün örneklerde sürümü sabitledik:

| Bileşen | Sürüm |
|---|---|
| ClickStack all-in-one imajı | `clickhouse/clickstack-all-in-one:2.49.0` |
| ClickHouse | 26.10.3.7 |
| OpenTelemetry Collector (ClickStack dağıtımı) | 0.165.0 tabanlı |

Docker imajlarının `latest` etiketi her zaman en yeni sürümü gösterir. Bugün `latest` ile `2.49.0` aynı imajdır, ama altı ay sonra olmayacak. Bu yüzden kitap boyunca `latest` yerine sürüm numarasını kullanacağız. Kitabı bitirdikten sonra yeni sürümlere geçmeniz elbette doğru olur.

## Özet

- ClickStack'in arayüzü **HyperDX** projesinden gelir. HyperDX adını hâlâ yapılandırma değişkenlerinde ve bazı mesajlarda göreceksiniz.
- ClickStack dört bileşenden oluşur: **ClickHouse** (veri), **OpenTelemetry Collector** (veri alımı), **ClickStack arayüzü** (ekranlar) ve **MongoDB** (arayüzün kendi durumu).
- Veri, **OTLP** ile Collector'a (4317 gRPC, 4318 HTTP) gelir, toplu hâlde ClickHouse'a yazılır ve arayüz (8080) tarafından SQL ile sorgulanır.
- Collector yapılandırmasını ve API anahtarını **OpAMP** (4320) üzerinden arayüzden alır.
- **ClickStack** kendi işlettiğiniz açık kaynak sürümdür. **ClickHouse Observability** ise ClickHouse Cloud'daki ticari üründür.
- Altı kurulum seçeneği vardır. Bu kitapta all-in-one ile başlayıp Docker Compose ve Helm'e geçeceğiz.

## Kendinizi sınayın

1. Bir log satırı ClickStack'te hangi bileşende saklanır? Bir dashboard'un tanımı nerede saklanır?
2. OTLP'nin kullandığı iki port hangileridir ve aralarındaki fark nedir?
3. Collector'a API anahtarı olmadan veri gönderildiğinde ne olur? Bu kontrolü mümkün kılan mekanizmanın adı nedir?
4. Açık kaynak ClickStack ile tam yönetilen ClickHouse Observability arasındaki temel fark nedir?
5. All-in-one imajı neden üretim için önerilmez? İki sebep sayın.
