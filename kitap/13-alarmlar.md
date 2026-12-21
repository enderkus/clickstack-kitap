# Bölüm 13 — Alarmlar: Sorunu Müşteriden Önce Duymak

Dashboard'lar, onlara bakan biri olduğu sürece işe yarar. Gece üçte kimse dashboard'a bakmaz. Bölüm 11'deki arıza gece yarısı yaşandı ve on dakika sürdü. O on dakikada 209 ödeme denemesinin 61'i başarısız oldu. Bunu müşteri hizmetlerinden gelen şikâyetle öğrendik. Daha iyisi mümkün: Sistemin kendisi "bir şeyler ters gidiyor" diye haber verebilir.

Alarm, bir sorunun tanımıdır. "Bir dakikada 10'dan fazla ödeme hatası olursa haber ver" dediğinizde ClickStack bu koşulu her dakika kontrol eder. Koşul sağlandığında belirlediğiniz adrese bir bildirim gönderir. Bir duman dedektörü gibi düşünebilirsiniz: Sürekli dinler, çoğu zaman sessizdir, dumanı algıladığı anda öter.

**Bu bölümde:**

- Bildirimleri yakalayan yerel bir webhook alıcısı kurmayı,
- Kayıtlı aramalara ve dashboard kutularına alarm eklemeyi,
- Canlı bir arıza taklidiyle alarmın tetiklenmesini ve çözülmesini izlemeyi,
- Alarmların ne zaman ve hangi veriyle değerlendirildiğini,
- Yeniden bildirim, ardışık pencere gibi gürültüyü azaltan ayarları,
- Bildirim gövdesini özelleştirmeyi öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-13-alarmlar/`

## 13.1 Bildirimler nereye gider?

ClickStack'in açık kaynak sürümü bildirimleri **webhook** ile gönderir. Webhook, bir olay olduğunda belirli bir adrese gönderilen HTTP isteğidir. Üç tür webhook tanımlanabilir:

- **Slack**: Bir Slack kanalına mesaj gönderir. Slack'te bir "Incoming Webhook" oluşturup adresini ClickStack'e verirsiniz.
- **incident.io**: Olay yönetimi aracı incident.io'ya uyarı gönderir.
- **Generic**: Herhangi bir adrese, gövdesini sizin belirlediğiniz bir JSON gönderir. Microsoft Teams, Mattermost, Discord, kendi yazdığınız bir servis ya da bir otomasyon aracı bu yolla bağlanır.

> **Not:** ClickStack belgelerine göre Slack'in API tabanlı entegrasyonu ve PagerDuty yalnızca ClickHouse Cloud'daki yönetilen sürümde var. Açık kaynak sürümde bu bölümdeki üç tür kullanılabilir.

Kitapta gerçek bir Slack çalışma alanı kullanmak yerine, gelen istekleri ekrana yazan küçük bir **webhook alıcısı** kuracağız. Böylece ClickStack'in tam olarak ne gönderdiğini göreceğiz. Alıcı, yalnızca Python'un standart kütüphanesini kullanan 30 satırlık bir programdır (`webhook-alici/alici.py`):

```python
class Alici(BaseHTTPRequestHandler):
    def do_POST(self):
        uzunluk = int(self.headers.get("Content-Length", 0))
        govde = self.rfile.read(uzunluk).decode("utf-8", errors="replace")
        ...
        print(f"--- {zaman} UTC  POST {self.path}  ({self.headers.get('Content-Type')})", flush=True)
        print(govde, flush=True)
        self.send_response(200)
```

Başlatın ve çalıştığını deneyin:

```bash
cd ornekler/bolum-13-alarmlar
docker compose up -d
curl -s -X POST localhost:9000/deneme -H 'Content-Type: application/json' -d '{"merhaba":"dünya"}'
docker compose logs webhook-alici
```

```text
webhook-alici-1  | Webhook alıcısı 9000 numaralı portta dinliyor
webhook-alici-1  | --- 00:56:30 UTC  POST /deneme  (application/json)
webhook-alici-1  | {
webhook-alici-1  |   "merhaba": "dünya"
webhook-alici-1  | }
```

Alıcı, `clickstack-ag` ağında `webhook-alici` adıyla çalışıyor. ClickStack ona `http://webhook-alici:9000` adresinden ulaşacak.

## 13.2 İlk engel: Özel adreslere webhook yasak

ClickStack'te ilk webhook'umuzu tanımlarken bir sürprizle karşılaştık. Webhook penceresindeki **Test Webhook** düğmesine bastığımızda şu hata geldi:

```text
Webhook URL resolves to a private or reserved address.
```

Bu bir güvenlik önlemi. Webhook adresini arayüzden kim tanımlarsa, ClickStack sunucusu o adrese istek gönderir. Bir saldırgan adres olarak `http://192.168.1.1/admin` gibi iç ağdaki bir sistemi yazarsa, ClickStack'i iç ağa saldırmak için bir köprü olarak kullanabilir. Bu tür saldırılara **SSRF** (Server-Side Request Forgery, sunucu tarafı istek sahteciliği) denir. ClickStack bu yüzden varsayılan olarak `localhost`, `10.x.x.x`, `172.16-31.x.x`, `192.168.x.x` gibi özel adreslere ve Docker servis adlarına (bunlar da özel IP'lere çözümlenir) webhook göndermez.

Slack gibi internetteki bir servisi kullanıyorsanız bu sizi etkilemez. Ama şirket içinde çalışan bir Mattermost, bir olay yönetim aracı ya da bizim alıcımız gibi iç ağdaki bir hedefe bildirim göndermek istiyorsanız, o hedefe açıkça izin vermeniz gerekir. Bunun için ClickStack'i `WEBHOOK_HOSTNAME_ALLOWLIST` ortam değişkeniyle başlatırsınız. Değişken, virgülle ayrılmış adlar alır.

Ortam değişkenleri container oluşturulurken verilir. Bu yüzden ClickStack container'ını silip yeniden oluşturacağız. Endişelenmeyin: Bölüm 3'ten beri bütün veriler `.volumes/` klasöründe duruyor, container silinince kaybolmaz. `baslat.sh` betiği bu değişkeni destekleyecek şekilde güncellendi:

```bash
docker rm -f clickstack
cd ornekler/bolum-03-ilk-kurulum
WEBHOOK_HOSTNAME_ALLOWLIST=webhook-alici ./baslat.sh
```

```text
ClickStack 2.49.0 başlatıldı.
Arayüzün hazır olması bekleniyor... hazır: http://localhost:8080
Collector'ın hazır olması bekleniyor hazır: http://localhost:4318 (OTLP/HTTP), localhost:4317 (OTLP/gRPC)
```

Hesabınız, API anahtarınız, kaynaklarınız, dashboard'larınız ve kayıtlı aramalarınız yerinde. Container'ı yeniden oluşturduğunuzda Bölüm 8 ve 9'daki ajanlar birkaç saniyelik kesintiyi kuyruklarında bekletip sonra göndermeye devam eder. Bölüm 8'deki kesinti deneyini hatırlayın.

> **Dikkat:** `WEBHOOK_HOSTNAME_ALLOWLIST`'e yalnızca güvendiğiniz hedefleri yazın. Bir ad yazdığınızda o adın alt alan adları da izinli olur: `sirket.local` yazmak `alarm.sirket.local`'a da izin verir. IP adresleri ise yalnızca birebir eşleşir.

## 13.3 Kayıtlı aramaya alarm

Bölüm 10'da "Ödeme hataları" adında bir arama kaydetmiştik: `ServiceName:"odeme-api" SeverityText:error`. Ona bir alarm bağlayalım. Sol menüdeki **Saved searches** altından aramayı açın ve sağ üstteki **Alerts** düğmesine tıklayın.

Önce bildirimlerin gideceği webhook'u tanımlayalım. Pencerenin alt kısmındaki **Add New Incoming Webhook**'a tıklayın ve şunları girin:

- **Service Type**: `Generic`
- **Webhook Name**: `Yerel alıcı`
- **Webhook URL**: `http://webhook-alici:9000/clickstack`

![Yeni webhook: Generic türü ve şablon değişkenleri](gorseller/bolum-13/02-webhook.png)

Generic türünü seçtiğinizde iki alan daha belirir: **Webhook Headers** ve **Webhook Body**. Başlıklar, alıcınız kimlik doğrulama istiyorsa (`Authorization: Bearer ...` gibi) kullanılır. Gövdeyi şimdilik varsayılan hâliyle bırakın, 13.8'de özelleştireceğiz. **Add Webhook** ile kaydedin.

Şimdi alarmın koşulunu girin:

- **Alert when**: `At least (≥)` `10` **lines appear within** `1 minute`
- **Send to**: `Yerel alıcı`

![Kayıtlı aramaya alarm ekleme penceresi](gorseller/bolum-13/01-alarm-penceresi.png)

Bu koşul şunu söylüyor: "Her dakika, son bir dakikada bu aramaya uyan satırları say. Sayı 10 veya daha fazlaysa alarm ver." Pencerenin altındaki **Threshold chart**, aramanın geçmiş verisini eşikle birlikte çizer. Eşiğin çok düşük ya da çok yüksek olup olmadığını alarmı kaydetmeden görmenizi sağlar. **Create alert** ile alarmı oluşturun.

> **Not:** Gerçek bir sistemde bir dakikalık pencere genellikle fazla hassastır. Kısa süreli bir dalgalanma bile alarm üretir. Biz sonuçları hızlıca görebilmek için bir dakika kullanıyoruz. Üretimde 5 dakika gibi bir pencere ile başlamak ve gürültüye göre ayarlamak daha sağlıklıdır.

Koşul listesinde sekiz karşılaştırma var: At least (≥), Below (<), Above (>), At most (≤), Equal to (=), Not equal to (≠), Between ve Outside. **Below** özellikle önemlidir: "Son 15 dakikada hiç sipariş log'u gelmediyse haber ver" gibi bir alarm, sessizce duran bir servisi yakalar. Hata üretmeyen ama hiçbir şey de yapmayan bir servis, hata alarmlarına hiç takılmaz.

## 13.4 Arızayı tetiklemek

Demo Mağaza'nın verisi geçmişte kalmış bir arızayı anlatıyor. Alarmlar ise şimdiki zamana bakar. Alarmı sınamak için canlı bir arıza gerekiyor. `ariza-simule.sh` betiği, belirttiğiniz süre boyunca her saniye ödeme servisi adına bir hata log'u gönderir:

```bash
export CLICKSTACK_API_KEY=...
./ariza-simule.sh 180
```

Betik 00:58:53'te başladı ve üç dakika sürdü. Bu sırada alıcının çıktısını izleyin (`docker compose logs -f webhook-alici`). İlk bildirim 01:00:00'da geldi:

```text
--- 01:00:00 UTC  POST /clickstack  (application/json)
{
  "text": "🚨 Alert for \"Ödeme hataları\" - 57 lines found | \n57 lines found, which meets or exceeds the threshold of 10 lines\nTime Range (UTC): [Dec 21 12:59:00 AM - Dec 21 1:00:00 AM)\n\n```\n\"2026-12-21T00:59:00.465760833Z\",\"odeme-api\",\"error\",\"kredi-karti\",\"\",\"Ödeme sağlayıcısı zaman aşımı (5000 ms)\"\n... | http://localhost:8080/search/6b287018a24f481a49617a3a?from=1797814740000&to=1797814800000&isLive=false | ALERT | 1797814740000 | 1797814800000 | 857f379eff1b8ff5b8128e019762af4f79a06ca7"
}
```

Varsayılan gövde, `|` işaretiyle ayrılmış alanlardan oluşan tek bir `text` alanı. Sırasıyla:

1. **Başlık**: `🚨 Alert for "Ödeme hataları" - 57 lines found`
2. **Mesaj**: Eşik bilgisi, zaman aralığı ve aramaya uyan ilk beş satır. Satırlar, kayıtlı aramanın sütunlarıyla geliyor (Bölüm 10'da eklediğimiz `yontem` ve `tutar` sütunları dahil).
3. **Bağlantı**: Tam o dakikanın aramasını açan adres. Bildirimi alan kişi tek tıkla kanıtlara ulaşır.
4. **Durum**: `ALERT`
5. **Pencerenin başı ve sonu**: Unix milisaniye cinsinden.
6. **Olay kimliği**: Bu tetiklenmeye özgü bir kimlik.

Arıza sürdükçe bildirimler geldi, arıza bitince de alarm kendiliğinden çözüldü:

| Bildirim zamanı | Pencere | Sayılan satır | Durum |
|---|---|---|---|
| — | 00:58-00:59 | 7 | Eşiğin altında, bildirim yok |
| 01:00:00 | 00:59-01:00 | 57 | 🚨 ALERT |
| 01:01:00 | 01:00-01:01 | 57 | 🚨 ALERT |
| 01:02:00 | 01:01-01:02 | 54 | 🚨 ALERT |
| 01:03:00 | 01:02-01:03 | 0 | ✅ OK, *The alert has been resolved.* |

Çözülme bildirimi de aynı biçimde geldi:

```text
"text": "✅ Alert for \"Ödeme hataları\" - 0 lines found | The alert has been resolved.\nTime Range (UTC): [Dec 21 1:02:00 AM - Dec 21 1:03:00 AM)\n | http://localhost:8080/search/... | OK | 1797814920000 | 1797814980000 | 857f379eff1b8ff5b8128e019762af4f79a06ca7"
```

Olay kimliği (son alan) tetiklenme ve çözülme bildirimlerinde aynı. Bildirimleri bir olay yönetim aracına aktarıyorsanız, bu kimlikle "bu çözülme, şu alarmın çözülmesidir" eşleştirmesini yapabilirsiniz.

## 13.5 Alarm ne zaman, hangi veriye bakar?

Tablodaki zamanlara dikkatle bakın. Her bildirim tam dakika başında geldi ve bir önceki dakikayı değerlendirdi. Bu iki sonuç doğurur.

**Gecikme.** 00:59:00'da başlayan bir hata, en erken 01:00:00'da haber verilir. Pencere 5 dakika olsaydı gecikme 5 dakikaya kadar çıkabilirdi. Pencere uzunluğu hem neyin sayılacağını hem de alarmın ne sıklıkla kontrol edileceğini belirler. ClickStack belgeleri de bunu söyler: Seçtiğiniz süre aynı zamanda değerlendirme sıklığıdır.

**Geç gelen veri.** 00:59-01:00 penceresinde alarm 57 satır saydı. Aynı pencereyi sonradan ClickHouse'ta saydığımızda 59 satır çıktı:

```sql
SELECT toStartOfMinute(Timestamp) AS dakika, count() AS satir
FROM otel_logs
WHERE ServiceName = 'odeme-api' AND ResourceAttributes['service.version'] = '1.9.1'
  AND Timestamp BETWEEN '2026-12-21 00:58:00' AND '2026-12-21 01:03:00'
GROUP BY dakika ORDER BY dakika
```

```text
   ┌──────────────dakika─┬─satir─┐
1. │ 2026-12-21 00:58:00 │     7 │
2. │ 2026-12-21 00:59:00 │    59 │
3. │ 2026-12-21 01:00:00 │    60 │
4. │ 2026-12-21 01:01:00 │    54 │
   └─────────────────────┴───────┘
```

01:00-01:01 penceresinde de 60 yerine 57 sayıldı. Eksik olan, her pencerenin son 2-3 saniyesi. Bölüm 8'den hatırlayın: ClickStack'in Collector'ı veriyi ClickHouse'a 5 saniyelik paketler hâlinde yazar. Alarm dakika başında çalıştığında, son saniyelerin log'ları henüz yazılmamış olur. Alarm o pencereyi bir daha değerlendirmez, geç gelen satırlar sayılmaz. 01:01-01:02 penceresinde fark yok, çünkü arıza 01:01:54'te bitmişti ve değerlendirme anına kadar her şey yazılmıştı.

Bu, eşiğe yakın durumlarda önemlidir. Eşiğiniz 60 olsaydı, gerçekte 60 hata olan bir dakika alarm üretmeyecekti. Bunun iki çaresi var:

- Eşiği, sınır değere yaslamadan biraz düşük seçin.
- Alarmın **Advanced Settings** bölümündeki **Start offset (min)** ayarını kullanın. Bu ayar, 5 dakika ve daha uzun pencerelerde görünür ve değerlendirme pencerelerini belirtilen dakika kadar kaydırır. Biz bu ayarı test etmedik.

Değerlendirme geçmişini sol menüdeki **Alerts** sayfasında görebilirsiniz:

![Alerts sayfası: değerlendirme geçmişi](gorseller/bolum-13/05-alerts-sayfasi.png)

Her alarmın sağındaki küçük çubuklar son değerlendirmeleri gösterir. Kırmızı çubuk, koşulun sağlandığı ve bildirim gönderilen bir değerlendirmedir. Yeşil çubuk, koşulun sağlanmadığı bir değerlendirmedir. Soldaki rozet alarmın şu anki durumunu gösterir: **Ok** ya da **Alert**.

## 13.6 Gürültüyü azaltmak

Birinci testte arıza üç dakika sürdü ve üç ayrı alarm bildirimi aldık. Gerçek bir arıza bir saat sürse 60 bildirim gelirdi. Bu, en kötü alarm hastalığıdır: Bildirimler o kadar çoğalır ki insanlar onları okumadan silmeye başlar. Önemli alarm da gürültünün içinde kaybolur. Buna **alarm yorgunluğu** denir.

Alarm penceresindeki **Advanced Settings** bölümünde bunun için iki ayar var:

![Alarmın gelişmiş ayarları](gorseller/bolum-13/03-gelismis-ayarlar.png)

- **Consecutive windows**: Alarmın tetiklenmesi için koşulun kaç pencere üst üste sağlanması gerektiği. 1'den büyük bir değer, tek bir dakikalık dalgalanmanın alarm üretmesini engeller. Bedeli, gerçek bir arızanın da o kadar pencere geç haber verilmesidir.
- **Re-notify every**: Alarm sürerken bildirimin en fazla kaç dakikada bir tekrarlanacağı.

**Re-notify every** ayarını 5 dakika yapıp aynı testi bu kez dört dakikalık bir arızayla tekrarladık:

| Bildirim zamanı | Pencere | Durum |
|---|---|---|
| 01:06:00 | 01:05-01:06 | 🚨 ALERT, 36 satır |
| 01:07, 01:08, 01:09, 01:10 | — | Alarm sürüyor, bildirim yok |
| 01:11:00 | 01:10-01:11 | ✅ OK, çözüldü |

Arıza 01:05:21 ile 01:09:25 arasında sürdü. Bu kez yalnızca iki bildirim aldık: biri başlangıçta, biri çözüldüğünde. Ayar olmasaydı arıza boyunca her dakika bir bildirim daha gelecekti. Çözülme bildirimi, yeniden bildirim süresini beklemeden geldi.

**Note** alanını da boş bırakmayın. Buraya yazdığınız metin bildirimle birlikte gönderilebilir (13.8'de `{{note}}` değişkenini göreceğiz). "Bu alarm ne demek, gelince ne yapmalıyım?" sorusunun cevabını, yani bir **runbook** bağlantısını buraya koymak, gece üçte uyanan nöbetçinin işini çok kolaylaştırır.

## 13.7 Dashboard kutusuna alarm

Alarmlar yalnızca aramalara değil, dashboard kutularına da bağlanabilir. Kutu alarmları bir sayının eşiği aşmasını izler. Bu sayı bir sayım olabileceği gibi p95 süre, hata yüzdesi ya da bir metriğin değeri de olabilir.

Bölüm 12'deki Kitapçı dashboard'una bir kutu ekleyelim. **Add** → **New Tile** ile yeni bir kutu açın:

- **Chart Name**: `Stok tükenmeleri`
- **Data Source**: `Logs`, Count of Events
- **Where**: `ServiceName:"katalog" "Stokta kalmadı"`

Bölüm 6'da katalog servisine, stokta olmayan bir kitap satılmaya çalışıldığında `Stokta kalmadı: kitap 5` gibi bir uyarı log'u yazdırmıştık. Bu kutu o log'ları sayıyor. Şimdi **Add alert**'e tıklayın. Kutunun sağında alarm bölümü açılır:

![Dashboard kutusuna alarm ekleme](gorseller/bolum-13/04-kutu-alarmi.png)

- **Trigger when the value**: `is at least (≥)` `1` **over** `1 minute`
- **Name**: `Stok tükendi`
- **Send to**: `Yerel alıcı`
- **Note**: Stok ekleme talimatı

**Add alert** ve ardından **Save** ile kutuyu kaydedin. Kutunun başlığındaki zil simgesi artık alarmı olduğunu gösterir. Alarmın çalışması için dashboard'un kaydedilmiş olması gerekir. Geçici (temporary) bir dashboard'a alarm eklenemez.

Stoku 3 olan Sefiller'i beş kez satın almayı deneyelim:

```bash
for i in 1 2 3 4 5; do
  curl -s -o /dev/null -w "Sefiller -> HTTP %{http_code}\n" -X POST "localhost:8088/sepet/5?adet=1"
  sleep 2
done
```

```text
Sefiller -> HTTP 200
Sefiller -> HTTP 200
Sefiller -> HTTP 200
Sefiller -> HTTP 409
Sefiller -> HTTP 409
```

Üç satış başarılı, son ikisi stok bittiği için `409 Conflict` ile reddedildi. Denemeler 01:01:06 ile 01:01:16 arasında yapıldı. Bir sonraki dakika başında bildirim geldi:

```text
--- 01:02:00 UTC  POST /clickstack  (application/json)
{
  "text": "🚨 Alert for \"Stok tükendi\" - 2 meets or exceeds 1 | \n2 meets or exceeds 1\nTime Range (UTC): [Dec 21 1:01:00 AM - Dec 21 1:02:00 AM)\n | http://localhost:8080/dashboards/6b287811a24f481a49619fa1?from=1797814440000&granularity=1+minute&to=1797815340000&highlightedTileId=jmvc0q97czi0oahy8snyfy | ALERT | ..."
}
```

Kutu alarmının bildirimi arama alarmınınkinden biraz farklı: Örnek satırlar yok, bağlantı dashboard'u açıyor ve `highlightedTileId` parametresiyle ilgili kutuyu vurguluyor. Bir dakika sonra, 01:03:00'da *The alert has been resolved.* bildirimi geldi.

> **İpucu:** Bölüm 12'deki SQL tabanlı kutulara da alarm eklenebilir, ama yalnızca Line, Stacked Bar ve Number türlerinde. Belgelere göre alarm, sorgunun döndürdüğü **son sayısal sütunu** eşikle karşılaştırır. Metin sütunları gruplama olarak kabul edilir ve her grup için ayrı alarm üretilir.

## 13.8 Bildirim gövdesini özelleştirmek

Varsayılan gövde okunabilir ama bir programın işlemesi için elverişsiz: Bütün bilgiler `|` işaretiyle ayrılmış tek bir metinde. Generic webhook'un gövdesi bir **şablondur** ve içinde değişkenler kullanabilirsiniz. Webhook penceresi kullanılabilecek değişkenleri listeler. Başlıcaları şunlar:

| Değişken | Anlamı |
|---|---|
| `{{title}}` | Alarm başlığı |
| `{{body}}` | Mesaj (Markdown) |
| `{{link}}` | ClickStack'te ilgili ekranın bağlantısı |
| `{{status}}` | `firing`, `resolved`, `no_data`, `pending` veya `error` |
| `{{value}}` | Alarmı tetikleyen ya da çözen değer (sayı) |
| `{{threshold}}` | Eşik (sayı) |
| `{{startTimeISO}}`, `{{endTimeISO}}` | Pencerenin başı ve sonu (ISO-8601) |
| `{{alertId}}` | Alarmın kalıcı kimliği, tekrarları ayıklamak için |
| `{{groupKey}}` | Gruplanmış alarmlarda tetiklenen grup |
| `{{note}}` | Alarmın notu (runbook bağlantısı gibi) |

Webhook'lar **Team settings** → **Webhooks** sayfasında listelenir ve buradan düzenlenir. `Yerel alıcı`'yı düzenleyip gövdeyi şöyle değiştirelim:

```json
{
  "baslik": "{{title}}",
  "durum": "{{status}}",
  "deger": {{value}},
  "esik": {{threshold}},
  "pencere": "{{startTimeISO}} - {{endTimeISO}}",
  "not": "{{note}}",
  "baglanti": "{{link}}"
}
```

`{{value}}` ve `{{threshold}}` tırnaksız yazıldı, çünkü sayı olarak eklenirler. Metin değişkenleri tırnak içinde: ClickStack metinlerdeki özel karakterleri JSON'a uygun biçimde kaçırır.

![Webhook gövdesini özel bir şablonla değiştirmek](gorseller/bolum-13/06-ozel-govde.png)

Stok alarmını bir kez daha tetiklediğimizde gelen bildirim:

```text
--- 01:15:00 UTC  POST /clickstack  (application/json)
{
  "baslik": "🚨 Alert for \"Stok tükendi\" - 1 meets or exceeds 1",
  "durum": "firing",
  "deger": 1,
  "esik": 1,
  "pencere": "2026-12-21T01:14:00.000Z - 2026-12-21T01:15:00.000Z",
  "not": "Stokta kalmayan bir kitap satılmaya çalışıldı. Stok ekleyin: `UPDATE kitaplar SET stok = 20 WHERE id = ...`",
  "baglanti": "http://localhost:8080/dashboards/6b287811a24f481a49619fa1?from=1797815220000&granularity=1+minute&to=1797816120000&highlightedTileId=jmvc0q97czi0oahy8snyfy"
}
```

Artık her alan ayrı ve bir program tarafından kolayca okunabilir. `durum` alanının değeri `firing`. Varsayılan gövdedeki `ALERT`'in şablon değişkenindeki karşılığı bu. Notu da bildirimin içinde görüyoruz: Nöbetçi, ne yapması gerektiğini bildirimin kendisinden okuyabilir.

> **Not:** Webhook'u düzenlerken adres alanı `http://webhook-alici:9000/****` gibi maskeli görünür: *URL is masked for security. Enter a new URL to update.* Webhook adresleri (özellikle Slack'inkiler) bir parola gibidir, adresi bilen herkes kanala mesaj gönderebilir. ClickStack bu yüzden adresi bir kez kaydettikten sonra tam olarak göstermez. Biz düzenleme sırasında adresi yeniden yazdık.

## 13.9 İyi bir alarm için birkaç ilke

- **Belirtiye alarm kurun, nedene değil.** "CPU yüzde 90'ı aştı" yerine "ödemelerin yüzde 2'den fazlası başarısız" diye alarm kurun. Kullanıcıyı etkileyen şey belirtidir. CPU yüzde 90'da olup her şey yolunda gidebilir.
- **Her alarm bir eylem gerektirmeli.** Bildirimi alan kişi "peki, ne yapayım?" diye soruyorsa, o alarm ya gereksizdir ya da notu eksiktir.
- **Oranlar sayılardan iyidir.** "10 hata" trafiğe göre değişen bir anlam taşır. Bölüm 12'deki hata yüzdesi formülünü bir kutuya koyup ona alarm bağlamak, trafik arttıkça kendiliğinden doğru kalan bir alarm verir.
- **Sessizliği de izleyin.** **Below** koşuluyla "hiç sipariş gelmiyor" durumunu yakalayın.
- **Alarmlarınızı test edin.** Bu bölümde yaptığımız gibi, bir alarmı kurduktan sonra koşulu bilerek tetikleyin ve bildirimin gerçekten geldiğini görün. Hiç çalmamış bir duman dedektörüne güvenmeyin.

## Temizlik

Webhook alıcısını kapatabilirsiniz. Alarmlar bir sonraki bölümlerde sessiz kalacak, çünkü koşulları sağlayan veri gelmeyecek. İsterseniz **Alerts** sayfasındaki **⋯** menüsünden ya da alarmın penceresindeki **Delete alert** ile silebilirsiniz.

```bash
cd ornekler/bolum-13-alarmlar && docker compose down
```

## Özet

- ClickStack'in açık kaynak sürümü bildirimleri Slack, incident.io ve Generic webhook ile gönderir.
- Özel ağdaki hedeflere (Docker servis adları, iç IP'ler) gönderim SSRF koruması nedeniyle varsayılan olarak engellidir. `WEBHOOK_HOSTNAME_ALLOWLIST` ile güvendiğiniz hedeflere izin verilir.
- **Kayıtlı arama alarmları** aramaya uyan satırları sayar. **Kutu alarmları** bir grafiğin değerini izler. İkisi de eşik, pencere ve hedef webhook ister.
- Pencere uzunluğu hem sayımın aralığını hem de değerlendirme sıklığını belirler. Değerlendirme pencere bittiği anda yapılır. Henüz yazılmamış son saniyelerin verisi sayılmaz, eşiği sınıra yaslamayın.
- Alarm sürdükçe varsayılan olarak her pencerede bildirim gelir. **Re-notify every** ve **Consecutive windows** gürültüyü azaltır. Koşul ortadan kalktığında "resolved" bildirimi gelir.
- Generic webhook'un gövdesi `{{status}}`, `{{value}}`, `{{link}}`, `{{note}}` gibi değişkenlerle özelleştirilebilir.

## Kendinizi sınayın

1. Bir alarmı "5 dakikada en az 100 hata" olarak kurdunuz. Hata 10:02:30'da başladı. Bildirimi en erken ne zaman, en geç ne zaman alırsınız?
2. Gerçekte 100 hatanın olduğu bir pencerede alarm 97 saydı ve tetiklenmedi. Neden olmuş olabilir? Ne yapardınız?
3. Ekibiniz şirket içindeki Mattermost sunucusuna (`mattermost.sirket.local`) bildirim göndermek istiyor ama Test Webhook hata veriyor. Hatanın nedeni ne, nasıl çözersiniz?
4. Bir servis tamamen durdu ve hiç log üretmiyor. Hata sayısına bakan alarmınız neden sessiz kalır? Bu durumu nasıl yakalarsınız?
5. Gece boyunca süren bir arızada nöbetçiye 300 bildirim gitti. Bunu azaltmak için hangi iki ayarı değiştirirsiniz ve her birinin bedeli nedir?
