# Sıfırdan Uzmanlığa ClickStack

### ClickHouse ile Açık Kaynak Gözlemlenebilirlik

**Yazar:** [Ender Kuş](https://www.linkedin.com/in/ender-kus/) · © 2026 Tüm hakları saklıdır · Yalnızca kişisel eğitim amaçlı kullanılabilir ([Lisans](LICENSE.md))

<!-- site:atla -->
**Okuyun:** [Web sürümü](https://enderkus.github.io/clickstack-kitap/) · [PDF](https://enderkus.github.io/clickstack-kitap/indir/sifirdan-uzmanliga-clickstack.pdf) · [EPUB](https://enderkus.github.io/clickstack-kitap/indir/sifirdan-uzmanliga-clickstack.epub)
<!-- /site:atla -->

Bu kitap, sistemlerini ve yazılımlarını izlemek isteyen ama "gözlemlenebilirlik" kelimesini belki ilk kez duyan birini, ClickStack'i üretim ortamında güvenle işletebilecek seviyeye taşımak için yazıldı.

Kitaptaki her komut, her yapılandırma dosyası ve her ekran görüntüsü, aşağıdaki sürümlerle gerçek bir ortamda çalıştırılarak doğrulandı. Bir şeyi denemeden yazmadık. Resmî belgelerle çalışan sistem arasında fark gördüğümüz yerlerde, çalışan sistemin davranışını esas alıp farkı not düştük.

## Test edilen sürümler

**ClickStack**

| Bileşen | Sürüm |
|---|---|
| ClickStack (all-in-one imajı) | `clickhouse/clickstack-all-in-one:2.49.0` |
| ClickStack ayrık imajları (Bölüm 15) | `clickhouse/clickstack:2.49.0`, `clickhouse/clickstack-otel-collector:2.49.0` |
| ClickHouse | 26.10.3.7 (Bölüm 15'te `clickhouse/clickhouse-server:26.10.3.7-alpine`) |
| ClickStack OpenTelemetry Collector | 0.165.0 tabanlı |
| MongoDB | all-in-one içinde 4.0.5; Bölüm 15'te `mongo:5.0.32-focal` |
| Tarayıcı SDK'sı (Bölüm 14) | `@clickhouse/clickstack-browser` 1.2.1 |

**Örnek uygulamalar ve altyapı**

| Bileşen | Sürüm |
|---|---|
| OpenTelemetry Collector Contrib (ajan, Bölüm 8–9) | `otel/opentelemetry-collector-contrib:0.167.0` |
| telemetrygen | v0.165.0 |
| Python / Flask / OpenTelemetry (Bölüm 6) | `python:3.12-slim`, Flask 3.1.3, `opentelemetry-distro` 0.67b2, `opentelemetry-exporter-otlp` 1.46.2 |
| Node.js / OpenTelemetry (Bölüm 7) | `node:24.12-alpine`, `@opentelemetry/auto-instrumentations-node` 0.85.0 |
| Nginx / PostgreSQL / Redis (Bölüm 9) | `nginx:1.30.9-alpine`, `postgres:17.7-alpine`, `redis:8.12.2-alpine` |

**Araçlar**

| Araç | Sürüm |
|---|---|
| Docker Engine / Compose | 29.9.2 / v5.6.1 |
| kind / kubectl / Helm (Bölüm 17) | 0.33.0 / 1.38.0 / 4.3.3 |
| ClickStack Helm şablonları (Bölüm 17) | `clickstack` 3.9.1, `clickstack-operators` 1.1.1 |
| Terraform / ClickHouse sağlayıcısı (Bölüm 18) | 1.17.3 / 3.53.0 |
| curl (Kubernetes Job'u) / jq | `curlimages/curl:8.24.0` / 1.8.1 |
| Playwright (ekran görüntüleri) | 1.66.1 |
| Test tarihi | Aralık 2026 |

Daha yeni bir sürüm kullanıyorsanız ekranlar ve bazı ayrıntılar farklı olabilir. Örnek betikler, sürümü `CLICKSTACK_SURUM` ortam değişkeniyle değiştirmenize izin verir. Ancak kitabı ilk kez okurken yukarıdaki sürümlerde kalmanızı öneririz.

## Depo yapısı

```
.
├── kitap/                     Bölümler ve ekler (Markdown)
│   ├── YAZIM-KILAVUZU.md      Yazarlar için dil ve terim kuralları
│   └── gorseller/bolum-NN/    Her bölümün ekran görüntüleri
├── ornekler/                  Her bölümün çalıştırılabilir örnekleri
│   ├── bolum-03-ilk-kurulum/  baslat.sh: kitabın ana ClickStack kurulumu
│   ├── bolum-04-opentelemetry/ ... bolum-19-uretim/
│   └── ortak/                 Birden çok bölümün kullandığı örnek veri üreticisi
├── araclar/
│   ├── ekran-goruntusu/       Ekran görüntülerini üreten Playwright betikleri (bolum-NN.js)
│   ├── test/                  Bölümleri sıfırdan çalıştırıp sonuçları denetleyen betikler
│   └── yayin/                 Kitabı web sitesi, PDF ve EPUB olarak derleyen araçlar
└── .github/workflows/         Her güncellemede siteyi derleyip GitHub Pages'te yayınlar
```

Her bölüm, örneklerinin bulunduğu klasörü başta belirtir ve her örnek klasöründe bir `README.md` vardır. Komutları kitaptan kopyalamak yerine bu klasörlerdeki betikleri çalıştırabilirsiniz. Betikler kitaptaki komutların birebir aynısıdır.

Web sitesi, PDF ve EPUB `araclar/yayin/derle.sh` ile üretilir. Yalnızca Docker ve Python 3 gerekir; ayrıntılar [`araclar/yayin/README.md`](araclar/yayin/README.md) dosyasında. `main` dalına her gönderimde GitHub Actions aynı betiği çalıştırıp siteyi yeniden yayınlar.

Ekran görüntüleri Docker içinde çalışan Playwright ile üretilir: `araclar/ekran-goruntusu/calistir.sh bolum-NN.js`. Kitabı yeni bir ClickStack sürümüyle doğrulamak için `araclar/test/bolum-03-04.sh` betiği Bölüm 3 ve 4'ü sıfırdan çalıştırır ve sonuçları denetler. Dikkat: Bölüm 3'ün verilerini siler.

## Gereksinimler

- Docker Engine 24 veya üzeri ve Docker Compose v2 veya üzeri (Docker Desktop da olur)
- En az 4 GB boş bellek (8 GB rahat çalışır)
- Linux veya macOS. Windows kullanıyorsanız betikleri **WSL 2** içinde çalıştırın.
- `curl`, `openssl`, `jq` ve `bash`
- Bölüm 17 için kind, kubectl ve Helm; Bölüm 18 için Terraform (isteğe bağlı)

## İçindekiler

**Kısım I — Başlangıç**

| # | Bölüm | Örnekler |
|---|---|---|
| — | [Önsöz](kitap/00-onsoz.md) | |
| 1 | [Gözlemlenebilirlik: Sistemlerimizi Neden ve Nasıl İzleriz?](kitap/01-gozlemlenebilirlik.md) | |
| 2 | [ClickStack ile Tanışma](kitap/02-clickstack-ile-tanisma.md) | |
| 3 | [İlk Kurulum: On Dakikada ClickStack](kitap/03-ilk-kurulum.md) | `bolum-03-ilk-kurulum` |
| 4 | [OpenTelemetry'nin Temelleri](kitap/04-opentelemetry-temelleri.md) | `bolum-04-opentelemetry` |

**Kısım II — Veriyi İçeri Almak**

| # | Bölüm | Örnekler |
|---|---|---|
| 5 | [ClickHouse'a Giriş](kitap/05-clickhouse-giris.md) | `bolum-05-clickhouse` |
| 6 | [Bir Python Uygulamasını Enstrümante Etmek](kitap/06-python-enstrumantasyon.md) | `bolum-06-python` |
| 7 | [Node.js ve Dağıtık İzleme](kitap/07-nodejs-dagitik-izleme.md) | `bolum-07-nodejs` |
| 8 | [OpenTelemetry Collector: Ajan Olarak Çalıştırmak](kitap/08-collector-ajan.md) | `bolum-08-collector` |
| 9 | [Altyapıyı İzlemek: Nginx, PostgreSQL ve Redis](kitap/09-altyapi-entegrasyonlari.md) | `bolum-09-entegrasyonlar` |

**Kısım III — Veriden Anlam Çıkarmak**

| # | Bölüm | Örnekler |
|---|---|---|
| 10 | [Arama: Lucene, SQL ve Filtreler](kitap/10-arama.md) | |
| 11 | [Bir Arızanın İzini Sürmek: Servis Haritası, Event Deltas ve Olay Desenleri](kitap/11-trace-analizi.md) | |
| 12 | [Dashboard'lar: Veriyi Bir Bakışta Görmek](kitap/12-dashboard.md) | `bolum-12-dashboard` |
| 13 | [Alarmlar: Sorunu Müşteriden Önce Duymak](kitap/13-alarmlar.md) | `bolum-13-alarmlar` |
| 14 | [Oturum Kaydı: Kullanıcının Gözünden Bakmak](kitap/14-oturum-kaydi.md) | `bolum-14-oturum` |

**Kısım IV — Üretime Hazırlık ve Uzmanlık**

| # | Bölüm | Örnekler |
|---|---|---|
| 15 | [Docker Compose ile Kurulum ve Güvenlik](kitap/15-compose-ve-guvenlik.md) | `bolum-15-compose` |
| 16 | [Veriyi Yönetmek: Yedek, Hız, Saklama Süresi](kitap/16-veri-yonetimi.md) | `bolum-16-veri` |
| 17 | [Kubernetes'e Helm ile Kurulum](kitap/17-kubernetes-helm.md) | `bolum-17-helm` |
| 18 | [ClickStack'i Kodla Yönetmek: REST API, Terraform ve MCP](kitap/18-kodla-yonetim.md) | `bolum-18-api` |
| 19 | [Üretime Hazırlık ve Sorun Giderme](kitap/19-uretim-ve-sorun-giderme.md) | `bolum-19-uretim` |

**Ekler**

| | Ek |
|---|---|
| A | [Port ve Komut Başvuru Kartı](kitap/ek-a-basvuru-karti.md) |
| B | [Türkçe–İngilizce Terimler Sözlüğü](kitap/ek-b-sozluk.md) |
| C | [Kaynaklar ve İleri Okuma](kitap/ek-c-kaynaklar.md) |

## Lisans

© 2026 Ender Kuş. Tüm hakları saklıdır.

Bu kitap ve örnekleri **yalnızca kişisel eğitim amacıyla** kullanılabilir: okuyabilir, indirebilir, örnekleri kendi bilgisayarınızda çalıştırıp değiştirebilirsiniz. Yazarın yazılı izni olmadan kopyalanması, çoğaltılması, başka bir yerde yayımlanması, dağıtılması, satılması, ticari amaçla kullanılması, çevrilmesi ve eğitim materyali olarak kullanılması yasaktır. Ayrıntılar ve üçüncü taraf içerikler (yazı tipleri, ticari markalar) için [LICENSE.md](LICENSE.md) dosyasına bakın.
