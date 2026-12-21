# Ek B — Türkçe–İngilizce Terimler Sözlüğü

Kitapta sektörde yerleşmiş İngilizce terimleri çoğu zaman olduğu gibi kullandık. İngilizce belgeleri, hata mesajlarını ve arayüzü okurken karşınıza bu adlarla çıkacaklar. Bu sözlük, her terimin kitapta nasıl geçtiğini, İngilizce karşılığını ve kısa bir açıklamasını veriyor. Parantez içindeki sayı, terimin ayrıntılı anlatıldığı bölümü gösteriyor.

| Kitapta | İngilizce | Kısa açıklama |
|---|---|---|
| ajan | agent | Bir sunucuda çalışıp oradaki log ve metrikleri toplayan Collector örneği (8) |
| alarm | alert | Bir koşul gerçekleşince bildirim gönderen kural (13) |
| alıcı | receiver | Collector'ın veri aldığı bileşen, örneğin `otlp` ya da `filelog` (8) |
| arayüz | UI, frontend | ClickStack'in tarayıcıda açılan yüzü, eski adıyla HyperDX (2) |
| arka uç | backend | Arayüzün arkasındaki API sunucusu, varsayılan portu 8000 (18) |
| attribute (öznitelik) | attribute | Bir log'a, span'e ya da metriğe eklenen anahtar-değer bilgisi (4) |
| bağlam yayılımı | context propagation | Trace kimliğinin servisten servise taşınması, `traceparent` başlığı (7) |
| bağlantı | connection | Arayüzün sorgu gönderdiği ClickHouse sunucusu tanımı (3) |
| Collector | OpenTelemetry Collector | Telemetriyi alan, işleyen ve bir hedefe ileten süreç. Kitapta bileşen adı olarak "Collector" (8) |
| dağıtık izleme | distributed tracing | Bir isteğin birden çok servisteki yolculuğunu izleme (7) |
| dashboard | dashboard | Birden çok grafiği tek ekranda toplayan pano (12) |
| dışa aktarıcı | exporter | Collector'ın veriyi gönderdiği bileşen, örneğin `clickhouse` ya da `otlphttp` (8) |
| enstrümantasyon | instrumentation | Bir uygulamaya telemetri üretme yeteneği kazandırmak (6) |
| eşik | threshold | Alarmın karşılaştırdığı değer (13) |
| geniş olay | wide event | Bağlamın tamamını tek kayıtta taşıyan olay (1) |
| gözlemlenebilirlik | observability | Bir sistemin iç durumunu dışarıdan ürettiği veriyle anlayabilme (1) |
| içe aktarma | import | Dashboard ya da Terraform kaynağını dışarıdan yükleme (12, 18) |
| idempotent | idempotent | Kaç kez çalıştırılırsa çalıştırılsın aynı sonucu veren işlem (18) |
| imaj | image | Container'ın çalıştığı paketlenmiş dosya sistemi (3) |
| işlemci | processor | Collector'da veriyi değiştiren, süzen ya da toplayan bileşen, örneğin `batch` (8) |
| izleme | monitoring | Önceden bilinen göstergeleri takip etme (1) |
| kaynak | source | Arayüzde bir ClickHouse tablosunun log, trace, metrik ya da oturum olarak tanımlanması (3) |
| kardinalite | cardinality | Bir alanın alabileceği farklı değer sayısı (5) |
| kayıtlı arama | saved search | Adıyla saklanan arama sorgusu (10) |
| kök span | root span | Bir trace'in ilk, ebeveyni olmayan span'i (7) |
| kurum anahtarı | organization API key | Takıma ait, süreli ve kapsamlı API anahtarı (18) |
| kişisel erişim anahtarı | personal access key | REST API, MCP ve Terraform için kişiye bağlı anahtar (18) |
| log | log | Bir olayın zaman damgalı metin kaydı (1) |
| materialized view | materialized view | Tabloya yazılan veriyi dönüştürüp başka bir tabloya aktaran ClickHouse nesnesi. ClickStack özet tablolarını bununla doldurur (19) |
| materyalize sütun | materialized column | Değeri yazma sırasında başka bir ifadeden hesaplanıp diske kaydedilen sütun (16) |
| metrik | metric | Zaman içinde ölçülen sayısal değer (1) |
| nabız | heartbeat, synthetic check | Sistemin uçtan uca çalıştığını sınamak için gönderilen deneme kaydı (19) |
| olay deseni | event pattern | Benzer log mesajlarını gruplayan özet (11) |
| oturum kaydı | session replay | Kullanıcının tarayıcıdaki oturumunun yeniden oynatılabilir kaydı (14) |
| örnekleme | sampling | Verinin yalnızca bir kısmını saklama (16) |
| pipeline | pipeline | Collector'da alıcı → işlemci → dışa aktarıcı zinciri (8) |
| resource | resource | Telemetriyi üreten varlığın bilgileri, örneğin `service.name` (4) |
| saklama süresi | retention, TTL | Verinin silinmeden önce tutulacağı süre (16) |
| servis haritası | service map | Servisler arası çağrıların grafiği (11) |
| seviye | severity | Log'un önem derecesi: `INFO`, `ERROR`... (4) |
| sorgu | query | Veritabanına sorulan soru (5) |
| span | span | Bir trace'in içindeki tek işlem adımı (4) |
| sağlık kontrolü | health check | Bir bileşenin çalışıp çalışmadığını soran düzenli denetim (19) |
| sarmalayıcı | wrapper | Asıl programı başlatıp çevresine davranış ekleyen betik (19) |
| tampon | buffer | Verinin yazılmadan önce bellekte beklediği yer (19) |
| telemetri | telemetry | Log, metrik ve trace'lerin genel adı (1) |
| trace | trace | Bir isteğin baştan sona izi, span'lerden oluşur (1) |
| uç nokta | endpoint | Bir servisin istek kabul ettiği adres (3) |
| veri alımı | ingestion | Telemetrinin sisteme girmesi (3) |
| yedek | backup | Verinin geri yüklenebilir kopyası (16, 19) |
| zaman damgası | timestamp | Olayın gerçekleştiği an (4) |

## Kısaltmalar

| Kısaltma | Açılımı | Kısa açıklama |
|---|---|---|
| API | Application Programming Interface | Programların birbirleriyle konuştuğu arayüz |
| CI | Continuous Integration | Kod değişikliklerini otomatik derleyip sınayan süreç |
| CRD | Custom Resource Definition | Kubernetes'e yeni kaynak türü ekleyen tanım (17) |
| KVKK | Kişisel Verilerin Korunması Kanunu | Türkiye'deki kişisel veri mevzuatı (14) |
| MCP | Model Context Protocol | Yapay zekâ asistanlarının dış araçlara bağlandığı protokol (18) |
| OpAMP | Open Agent Management Protocol | Collector'ın yapılandırmasını uzaktan yöneten protokol (3) |
| OTel | OpenTelemetry | Telemetri üretmek ve taşımak için açık standart (4) |
| OTLP | OpenTelemetry Protocol | OpenTelemetry'nin veri taşıma protokolü, gRPC (4317) ve HTTP (4318) (4) |
| PID 1 | Process ID 1 | Bir container'ın ilk süreci; sinyalleri ilk o alır (19) |
| SDK | Software Development Kit | Uygulamaya eklenen kütüphane paketi (6) |
| SSRF | Server-Side Request Forgery | Sunucunun iç ağa istek göndermeye kandırılması (13) |
| TLS | Transport Layer Security | Bağlantıyı şifreleyen protokol, HTTPS'in temeli (15) |
| TTL | Time To Live | ClickHouse'ta saklama süresi kuralı (16) |
