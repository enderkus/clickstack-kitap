# Bölüm 18 — ClickStack'i Kodla Yönetmek: REST API, Terraform ve MCP

Şimdiye kadar dashboard'ları, alarmları ve kayıtlı aramaları arayüzde tıklayarak kurduk. Tek bir ortam ve birkaç dashboard için bu yeterli. Ama ortam sayısı arttığında işler değişir. Test ve üretim ortamlarında aynı dashboard'ların bulunması gerekir. Her dağıtımdan sonra hata sayısına otomatik olarak bakılmalı, planlı bakım sırasında alarmlar susturulmalıdır. Bunları elle yapmak hem zaman alır hem de hataya açıktır.

ClickStack bu işler için üç kapı sunuyor. **REST API**, betiklerin ve CI hatlarının ClickStack'le konuştuğu kapı. **Terraform sağlayıcısı**, dashboard ve alarmları altyapı kodunun bir parçası olarak yönetmenizi sağlıyor. **MCP sunucusu** ise yapay zekâ asistanlarının ClickStack'teki verileri sorgulamasına ve nesneleri yönetmesine izin veriyor. Bu bölümde üçünü de çalıştıracak, hangi anahtarın hangi kapıyı açtığını deneyerek göreceğiz.

**Bu bölümde:**

- Personal access key ve kurum anahtarları arasındaki farkı,
- REST API ile grafik verisi sorgulamayı ve ham kayıt aramayı,
- Bir dashboard'u JSON dosyasından kurup güncellemeyi,
- Dağıtım sırasında alarmları susturmayı,
- Terraform ile dashboard, webhook ve alarm yönetmeyi,
- Var olan nesneleri Terraform'a aktarmayı,
- MCP sunucusunun ne sunduğunu ve sınırlarını öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-18-api/`

## 18.1 Üç kapı, iki anahtar

Önce resmin bütününe bakalım:

| Kapı | Kim kullanır? | Adres (yerel kurulum) |
|---|---|---|
| **REST API (v2)** | Betikler, CI hatları, kendi araçlarınız | `http://localhost:8000/api/v2/...` |
| **Terraform** | Altyapıyı kodla yöneten ekipler | REST API'yi kullanır |
| **MCP sunucusu** | Claude Code, Cursor, VS Code gibi yapay zekâ asistanları | `http://localhost:8080/api/mcp` |

Üç kapı da aynı tür anahtarla açılır. Bölüm 3'te **Team settings → API keys** sayfasındaki üç anahtarı tanımıştık. Veri göndermek için kullandığımız **Ingestion API key** bu kapıların hiçbirini açmaz. Buradaki işler için diğer iki anahtar var:

![API keys sayfası: Ingestion API key, Personal access key ve henüz boş olan Organization API keys bölümü](gorseller/bolum-18/01-api-anahtarlari.png)

- **Personal access key:** Sizin adınıza çalışır. Arayüzün tarifiyle "MCP, API ve Terraform için sizin yerinize hareket eder". Kişiye bağlıdır, takımdan ayrılan birinin anahtarı da onunla birlikte gitmelidir.
- **Organization API keys:** Bir kişiye değil takıma aittir. CI hatları ve paylaşılan araçlar için oluşturulur. Süresi ve hangi kapıdan girebileceği sınırlanabilir. Bunlara 18.10'da döneceğiz.

Bu bölümdeki betikler anahtarı `CLICKSTACK_ERISIM_ANAHTARI` ortam değişkeninden okur. Anahtarı sayfadan kopyalayıp terminale yazın:

```bash
export CLICKSTACK_ERISIM_ANAHTARI=<kişisel-erişim-anahtarınız>
```

> **Dikkat:** Kitap boyunca `CLICKSTACK_API_KEY` değişkenini veri gönderme anahtarı (Ingestion API key) için kullandık. Terraform sağlayıcısı ve arayüzün ürettiği Terraform dosyaları ise aynı adı **Personal access key** için kullanıyor. Terminalinizde eski değer duruyorsa Terraform onu alır ve şu hatayı verir: `GET /api/v2/sources: unexpected status 401`. Biz bu karışıklığı önlemek için bu bölümde farklı bir değişken adı seçtik.

## 18.2 API'nin adresi: 8000 mi, 8080 mi?

Belgelere göre REST API, arayüzden ayrı bir sunucuda, **8000** numaralı portta çalışıyor. Bölüm 3'teki kurulumumuz yalnızca arayüz portunu (8080) dışarı açıyordu. `baslat.sh` betiğine bunun için yeni bir seçenek ekledik. Ortam değişkenleri container oluşturulurken verildiğinden, Bölüm 13'teki gibi container'ı silip yeniden oluşturuyoruz. Veriler `.volumes/` klasöründe durduğu için kaybolmaz:

```bash
cd ornekler/bolum-03-ilk-kurulum
docker rm -f clickstack
WEBHOOK_HOSTNAME_ALLOWLIST=webhook-alici API_PORTU=8000 ./baslat.sh
```

`API_PORTU` verildiğinde betik `docker run` komutuna `-p 127.0.0.1:8000:8000` ekler. Port, Bölüm 3'teki diğer portlar gibi yalnızca kendi bilgisayarınızdan erişilebilir.

Peki üretimde arka uç portu açık değilse ne olacak? Denedik. Arayüz portu üzerinden `/api/v2/sources` adresi `404` döndü. `/api/api/v2/sources` adresi ise çalıştı:

```text
/api/v2/sources        404
/api/api/v2/sources    200
```

İlk bakışta tuhaf görünen bu çift `/api`'nin açıklaması basit. Arayüz sunucusu `/api` ile başlayan istekleri arka uca iletirken bu öneki bir kez siler. `/api/api/v2/sources` isteği arka uca `/api/v2/sources` olarak ulaşır. MCP adresi de aynı mantıkla çalışıyor: arayüzdeki `/api/mcp`, arka uçtaki `/mcp`'dir. Belgeler bunu MCP sayfasında açıkça yazıyor. Arayüzün kendisi de 18.9'da göreceğimiz Terraform dosyasında API adresi olarak `http://localhost:8080/api` yazıyor.

Kısacası iki adres de aynı API'ye çıkıyor:

| Erişim | Taban adres |
|---|---|
| Arka uç portu açıksa | `http://localhost:8000/api/v2` |
| Yalnızca arayüz portu açıksa | `http://localhost:8080/api/api/v2` |

Örneklerimizde belgelerdeki gibi 8000'i kullandık. `api.sh`, `CLICKSTACK_API` değişkeniyle diğer adrese yönlendirilebiliyor.

Yanıt başlıkları bir de sınır gösteriyor: `ratelimit-limit: 600` ve `ratelimit-policy: 600;w=60`. Belgelere göre bu sınır kullanıcı başına dakikada 600 istek. Bir döngü içinde API'yi çağıran betikler yazarken bunu aklınızda tutun.

## 18.3 İlk istek: kaynakları listelemek

`api.sh` küçük bir yardımcı. Yöntemi ve yolu alıyor, anahtarı `Authorization: Bearer` başlığıyla ekliyor, gövde varsa gönderiyor:

```bash
API="${CLICKSTACK_API:-http://localhost:8000/api/v2}"
YONTEM="$1"; YOL="$2"; GOVDE="${3:-}"
ARGS=(-sS -X "$YONTEM" "$API/$YOL" -H "Authorization: Bearer $CLICKSTACK_ERISIM_ANAHTARI")
if [ -n "$GOVDE" ]; then
  ARGS+=(-H 'Content-Type: application/json' --data-binary @"$GOVDE")
fi
curl "${ARGS[@]}"
```

Gövde yerine `-` yazarsanız `curl` gövdeyi standart girdiden okur. Diğer betikler JSON'u `jq` ile üretip bu yolla gönderiyor.

Hemen hemen her isteğin bir **kaynak kimliğine** (source ID) ihtiyacı var. Bölüm 3'te kurduğumuz Logs, Traces, Metrics ve Sessions kaynaklarını listeleyelim:

```bash
./api.sh GET sources | jq -r '.data[] | "\(.id)  \(.kind)  \(.name)"'
```

```text
6b2857f051d68201b77932a6  log  Logs
6b2857f051d68201b77932a8  trace  Traces
6b2857f051d68201b77932aa  metric  Metrics
6b2857f051d68201b77932ac  session  Sessions
```

Kimlikler kurulumdan kuruluma değişir. Bu yüzden betiklerimiz kimliği hiçbir yere sabit yazmıyor, her seferinde türüne göre buluyor:

```bash
TRACES=$(./api.sh GET sources | jq -r '.data[] | select(.kind == "trace") | .id')
```

Anahtarsız ya da yanlış anahtarla gelen istek `401` ve `Unauthorized` yanıtı alır.

> **Not:** Kişisel erişim anahtarı yalnızca `/api/v2` altındaki dış API'yi açıyor. Arayüzün kendi iç uç noktaları (örneğin `/me`) aynı anahtarla `401` döndü. Arayüzün kullandığı iç API'ye betik yazmayın: belgelenmemiştir ve sürümler arasında değişebilir.

## 18.4 Grafik verisi sorgulamak

`POST /api/v2/charts/series`, Chart Explorer'ın yaptığını API üzerinden yapar. Bir zaman aralığı, bir dilim genişliği (granularity) ve bir ya da daha çok seri verirsiniz. Her seri bir kaynak, bir toplama fonksiyonu, bir filtre ve isteğe bağlı bir gruplama içerir. `grafik-verisi.sh` son bir saatte servis başına span sayısını ve ortalama süreyi istiyor:

```bash
jq -n --arg kaynak "$TRACES" --argjson bas "$BASLANGIC" --argjson bit "$BITIS" '{
  startTime: $bas, endTime: $bit, granularity: "15m",
  series: [
    { sourceId: $kaynak, aggFn: "count",                  where: "", groupBy: ["ServiceName"] },
    { sourceId: $kaynak, aggFn: "avg",   field: "Duration", where: "", groupBy: ["ServiceName"] }
  ]
}' | ./api.sh POST charts/series -
```

Kitapçı uygulamasına Bölüm 9'daki `trafik.sh` ile biraz istek gönderdikten sonra çalıştırdık:

```json
{
  "data": [
    {
      "ts_bucket": 1797829200000,
      "group": ["katalog"],
      "series_0.data": "630",
      "series_1.data": 97216975.70476191
    },
    {
      "ts_bucket": 1797829200000,
      "group": ["web"],
      "series_0.data": "900",
      "series_1.data": 105699965.20111111
    }
  ]
}
```

Bu çıktıda iki ayrıntıya dikkat edin:

- **Sayılar metin olarak geliyor.** `count` sonucu `"630"` biçiminde, tırnak içinde. ClickHouse 64 bitlik tam sayıları JSON'da metin olarak gönderiyor, çünkü JavaScript bu büyüklükteki sayıları hassasiyet kaybetmeden tutamaz. Hesap yapacaksanız `jq` içinde `tonumber` kullanın.
- **Süre nanosaniye cinsinden.** `Duration` sütunu nanosaniye tutuyor. `97216975.7` yaklaşık 97 milisaniye demek.

`startTime` ve `endTime` milisaniye cinsinden Unix zamanı. Betikte `$(date +%s) * 1000` ile hesaplıyoruz.

Bu uç noktanın en kullanışlı yanı otomasyon. `hata-sayisi.sh`, 5 dakikalık dilimlerde servis başına hatalı span sayısını okunur bir biçimde yazıyor:

```bash
./hata-sayisi.sh
```

```text
05:10  web  30 hata
```

Bir CI hattında, dağıtımdan birkaç dakika sonra bu sayıya bakıp eşik aşılmışsa dağıtımı başarısız saymak birkaç satırlık iş.

## 18.5 Ham kayıtları aramak

`POST /api/v2/search`, arama ekranının API karşılığı. Bir kaynak, bir zaman aralığı ve Lucene ya da SQL dilinde bir filtre verirsiniz. Satırları geri alırsınız. `ara.sh` son bir saatteki hatalı span'leri getiriyor:

```bash
SECIM="Timestamp, ServiceName, SpanAttributes['url.path'] AS yol, SpanAttributes['http.response.status_code'] AS durum, round(Duration / 1e6) AS sure_ms"
jq -n --arg kaynak "$TRACES" --arg filtre "$FILTRE" --arg secim "$SECIM" \
      --arg bas "$(date -u -d '-1 hour' +%Y-%m-%dT%H:%M:%SZ)" '{
  sourceId: $kaynak, startTime: $bas, where: $filtre, select: $secim, maxResults: 5
}' | ./api.sh POST search -
```

```text
{"Timestamp":"2026-12-21T05:13:41.831000000Z","ServiceName":"web","yol":"/kitaplar/99","durum":"404","sure_ms":7}
{"Timestamp":"2026-12-21T05:13:41.140000000Z","ServiceName":"web","yol":"/kitaplar/99","durum":"404","sure_ms":6}
{"Timestamp":"2026-12-21T05:13:39.840000000Z","ServiceName":"web","yol":"/kitaplar/99","durum":"404","sure_ms":6}
{"Timestamp":"2026-12-21T05:13:38.397000000Z","ServiceName":"web","yol":"/kitaplar/99","durum":"404","sure_ms":7}
{"Timestamp":"2026-12-21T05:13:36.862000000Z","ServiceName":"web","yol":"/kitaplar/99","durum":"404","sure_ms":6}
{"rows":5}
```

Hatalı span'lerin hepsi `web` servisinin katalog servisine yaptığı ve `404` alan çağrılar. Bunlar istemci (`Client`) span'leri. OpenTelemetry'nin HTTP kurallarına göre istemci span'i 4xx yanıt alınca hata olarak işaretlenir. Aynı isteği karşılayan sunucu span'i ise işaretlenmez, çünkü "kitap bulunamadı" sunucu açısından bir arıza değildir.

Zaman aralığı burada ISO 8601 biçiminde (`2026-12-21T04:13:41Z`). `charts/series` ise milisaniye istiyordu. İki uç nokta arasındaki bu farka dikkat edin.

`select` alanına yazdığınız her ifade ClickHouse'ta çalışan bir SQL ifadesi. Map sütunlarındaki anahtarlar tek tırnak ister: `SpanAttributes['url.path']`. Bu tırnaklar betikte bir tuzak kuruyor. İfadeyi `jq` programının içine doğrudan yazarsanız, programı saran tek tırnaklar içtekileri yutar ve ClickHouse `Unknown expression or function identifier 'url.path'` hatası verir. Biz bu hatayı aldıktan sonra ifadeyi ayrı bir değişkene koyup `--arg` ile geçirdik.

Belgelere göre `maxResults` en çok 2000, `offset` en çok 10000 olabiliyor. Daha derin sayfalama için son satırın zaman damgasını bir sonraki isteğin filtresine eklemeniz öneriliyor.

## 18.6 Dashboard'u kodla kurmak

Bölüm 12'de dashboard'ları arayüzden JSON olarak dışa aktarıp geri yüklemiştik. API ile bu işi tamamen otomatik yapabiliriz. Yalnız iki biçim birebir aynı değil: arayüzün dışa aktardığı dosya kaynağı adıyla (`source`), API ise kimliğiyle (`sourceId`) gösteriyor. `dashboard.json` üç karoluk bir dashboard tanımlıyor. Kaynak kimliği yerine `TRACES` yer tutucusu var:

```json
{
  "name": "Kitapçı — API ile oluşturuldu",
  "tags": ["bolum-18", "kod-olarak"],
  "tiles": [
    {
      "name": "Servis başına istek",
      "x": 0, "y": 0, "w": 12, "h": 6,
      "config": {
        "displayType": "line",
        "sourceId": "TRACES",
        "select": [{ "aggFn": "count", "where": "SpanKind:Server", "whereLanguage": "lucene", "alias": "istek" }],
        "groupBy": "ServiceName"
      }
    },
    ...
  ]
}
```

Dosyanın tamamında bir de "Hatalı span" sayı karosu ve bir "p95 süre (ms)" çizgi grafiği var. p95 için `"aggFn": "quantile", "level": 0.95` ve `"valueExpression": "Duration / 1e6"` kullanılıyor. Bölmeyle süreyi milisaniyeye çeviriyoruz.

`dashboard-yukle.sh` üç adım atıyor:

1. Yer tutucuyu gerçek kaynak kimliğiyle değiştirir.
2. Tanımı `POST /api/v2/dashboards/validate` ile doğrular. Bu uç nokta hiçbir şey kaydetmez, yalnızca tanımın geçerli olup olmadığını söyler.
3. Aynı adda bir dashboard varsa `PUT` ile günceller, yoksa `POST` ile oluşturur.

Üçüncü adım önemli. Betiği kaç kez çalıştırırsanız çalıştırın tek bir dashboard olur. Buna **idempotent** davranış denir ve otomasyonda aranan bir özelliktir. İlk çalıştırma:

```text
1) Doğrulama:
{"valid":true,"errors":[]}
2) 'Kitapçı — API ile oluşturuldu' oluşturuluyor:
{"id":"6b28b60d19ee6dc64a8be872","name":"Kitapçı — API ile oluşturuldu","karo":3}
```

İkinci çalıştırma:

```text
1) Doğrulama:
{"valid":true,"errors":[]}
2) 'Kitapçı — API ile oluşturuldu' zaten var (6b28b60d19ee6dc64a8be872), güncelleniyor:
{"id":"6b28b60d19ee6dc64a8be872","name":"Kitapçı — API ile oluşturuldu","karo":3}
```

Dashboard arayüzde hemen göründü:

![API ile oluşturulan üç karoluk dashboard: servis başına istek, hatalı span sayısı, p95 süre](gorseller/bolum-18/02-api-ile-dashboard.png)

Doğrulama adımı hatayı kaydetmeden önce yakalıyor. Bir karoda toplama fonksiyonunu bilerek yanlış yazdık (`"aggFn": "ortalama"`):

```text
{"valid":false,"errors":[{"path":"tiles.1.config.select.0.aggFn","message":"Invalid enum value. Expected 'avg' | 'count' | 'count_distinct' | 'last_value' | 'max' | 'min' | 'quantile' | 'sum' | 'any' | 'none' | 'increase', received 'ortalama'"}]}
```

Hata mesajı hem yeri (`tiles.1.config.select.0.aggFn`) hem de geçerli değerleri gösteriyor. CI hattında yalnızca doğrulama adımını çalıştırarak, dashboard dosyasındaki bir yazım hatasını birleştirme (merge) öncesinde yakalayabilirsiniz.

> **İpucu:** Elinizdeki bir dashboard'un API biçimindeki JSON'unu görmek için `./api.sh GET dashboards/<id>` yeterli. Arayüzde kurduğunuz bir dashboard'u bu yolla dosyaya alıp kod olarak yönetmeye başlayabilirsiniz.

## 18.7 Dağıtım sırasında alarmları susturmak

Planlı bir dağıtımda servisler birkaç dakika hata verebilir. Bu sırada alarmların çalması gürültüden başka bir şey üretmez. API, bir alarmı belirli bir saate kadar susturmaya izin veriyor: `POST /api/v2/alerts/{id}/silenced` ve gövdede `mutedUntil`. `alarmlari-sustur.sh` bir etiketi taşıyan bütün alarmları bulup susturuyor:

```bash
./alarmlari-sustur.sh terraform 30
```

```text
6b28b6a919ee6dc64a8be927: 2026-12-21T05:53:05.000Z saatine kadar susturuldu
```

Alarmın durumuna baktığımızda kimin, ne zaman, hangi saate kadar susturduğu görünüyor:

```text
{"id":"6b28b6a919ee6dc64a8be927","silenced":{"by":"6b2857ef51d68201b7793299","at":"2026-12-21T05:23:05.363Z","until":"2026-12-21T05:53:05.000Z"}}
```

Dağıtım erken biterse susturmayı kaldırmak için:

```bash
./alarmlari-sustur.sh terraform kaldir
```

```text
6b28b6a919ee6dc64a8be927: susturma kaldırıldı
```

Burada susturduğumuz alarm, bir sonraki bölümde Terraform ile kuracağımız alarm. Etiketleri nereden aldığını da orada göreceğiz.

## 18.8 Terraform ile yönetmek

API ile yazdığımız betikler işe yarıyor, ama her nesne türü için "var mı, yoksa oluştur, varsa güncelle" mantığını kendimiz kurmak zorundayız. **Terraform** bu mantığı genel olarak çözen bir araç. İstediğiniz durumu bir dosyada tarif edersiniz. Terraform mevcut durumla karşılaştırır, aradaki farkı gösterir ve onayınızla uygular.

ClickStack nesneleri ClickHouse'un resmî Terraform sağlayıcısıyla (provider) yönetiliyor. Sağlayıcının belgeleri, kendi sunucunuzda çalışan (açık kaynak) ClickStack için yalnızca iki ayar istiyor: API'nin taban adresi ve kişisel erişim anahtarı. ClickHouse Cloud bilgileri gerekmiyor.

Kullandığımız sürümler:

| Araç | Sürüm |
|---|---|
| Terraform | 1.17.3 |
| ClickHouse/clickhouse sağlayıcısı | 3.53.0 |

> **Not:** Sağlayıcının ClickStack kaynakları kendi belgelerinde de, arayüzün ürettiği dosyalarda da **alpha** olarak işaretli. Davranışları sağlayıcı sürümleri arasında değişebilir. Sürümü sabitleyin ve yükseltmeden önce sürüm notlarını okuyun.

`terraform/main.tf` dosyası bir webhook, bir dashboard ve o dashboard'daki bir karoya bağlı bir alarm tanımlıyor. Önemli parçalarına bakalım:

```hcl
provider "clickhouse" {
  clickstack_endpoint = var.clickstack_adres            # http://localhost:8000
  clickstack_api_key  = var.clickstack_erisim_anahtari
}

# Kaynak kimliğini elle yazmak yerine adıyla bul
data "clickhouse_clickstack_source" "traces" {
  name = "Traces"
  kind = "trace"
}

resource "clickhouse_clickstack_webhook" "alici" {
  name    = "Terraform alıcısı"
  service = "generic"
  url     = "http://webhook-alici:9000/terraform"
}

resource "clickhouse_clickstack_dashboard" "kitapci" {
  dashboard_json = jsonencode({
    name  = "Kitapçı — Terraform"
    tags  = ["bolum-18", "terraform"]
    tiles = [ ... "Servis başına istek" ve "Hatalı span" karoları ... ]
  })
}

resource "clickhouse_clickstack_alert" "hata_artisi" {
  source       = "tile"
  dashboard_id = clickhouse_clickstack_dashboard.kitapci.id
  tile_id      = clickhouse_clickstack_dashboard.kitapci.tile_ids["Hatalı span"]
  channels = [{
    type       = "webhook"
    webhook_id = clickhouse_clickstack_webhook.alici.id
  }]
  threshold      = 50
  threshold_type = "above"
  interval       = "5m"
  name           = "Kitapçı: 5 dakikada 50'den fazla hatalı span"
}
```

Dashboard tanımı, 18.6'daki API biçiminin aynısı. Terraform onu `jsonencode` ile metne çeviriyor. Webhook adresi, Bölüm 13'teki yerel alıcıyı gösteriyor. ClickStack'i `WEBHOOK_HOSTNAME_ALLOWLIST=webhook-alici` ile başlattığımız için bu iç adrese izin var.

En ilginç satır `tile_id`. Karo kimliklerini sunucu atar, siz dosyaya yazamazsınız. Sağlayıcı bu yüzden dashboard kaynağına `tile_ids` adında bir harita ekliyor. Bu haritada her karonun kimliği karonun adıyla tutuluyor. Alarm, karoyu adıyla buluyor.

Çalıştıralım. Anahtarı Terraform'a bir değişken olarak veriyoruz:

```bash
cd terraform
export TF_VAR_clickstack_erisim_anahtari="$CLICKSTACK_ERISIM_ANAHTARI"
terraform init
terraform plan
```

```text
data.clickhouse_clickstack_source.traces: Reading...
data.clickhouse_clickstack_source.traces: Read complete after 0s [id=6b2857f051d68201b77932a8]
  # clickhouse_clickstack_alert.hata_artisi will be created
  # clickhouse_clickstack_dashboard.kitapci will be created
  # clickhouse_clickstack_webhook.alici will be created
Plan: 3 to add, 0 to change, 0 to destroy.
```

```bash
terraform apply
```

```text
clickhouse_clickstack_webhook.alici: Creation complete after 0s [id=6b28b6a919ee6dc64a8be919]
clickhouse_clickstack_dashboard.kitapci: Creation complete after 0s [id=6b28b6a919ee6dc64a8be921]
clickhouse_clickstack_alert.hata_artisi: Creating...
clickhouse_clickstack_alert.hata_artisi: Creation complete after 0s [id=6b28b6a919ee6dc64a8be927]

Apply complete! Resources: 3 added, 0 changed, 0 destroyed.

Outputs:

dashboard_id = "6b28b6a919ee6dc64a8be921"
karo_kimlikleri = tomap({
  "Hatalı span" = "6b28b6a919ee6dc64a8be920"
  "Servis başına istek" = "6b28b6a919ee6dc64a8be91f"
})
```

Terraform sırayı kendisi belirledi. Alarm hem dashboard'a hem webhook'a bağlı olduğu için en son oluşturuldu. API'den kontrol ettiğimizde alarm doğru karoya bağlıydı. Dosyada alarm için etiket yazmamıştık, ama alarm `["bolum-18", "terraform"]` etiketlerini taşıyordu. Sağlayıcının belgelerine göre etiket verilmezse sunucu dashboard'un etiketlerini kopyalıyor. 18.7'deki susturma betiği alarmı bu etiketle buldu.

### Kod değişince ne oluyor?

Eşiği dosyada 50'den 30'a indirip `terraform apply` çalıştırdık. Terraform yalnızca alarmı yerinde güncelledi:

```text
      ~ threshold      = 50 -> 30
Plan: 0 to add, 1 to change, 0 to destroy.
```

### Arayüzde değişiklik yapılırsa ne oluyor?

Sağlayıcının belgeleri dashboard'lar için açık bir uyarı içeriyor: arayüzde yapılan değişiklikleri Terraform fark etmez. Bunu denedik. Dashboard'un adını API üzerinden "Kitapçı — Terraform (arayüzde değişti)" yaptık ve `terraform plan` çalıştırdık:

```text
No changes. Your infrastructure matches the configuration.
```

Terraform farkı görmedi. Ardından dosyada bir karonun yüksekliğini değiştirip `apply` yaptık. Terraform dashboard'un tamamını dosyadaki haliyle yeniden yazdı. Arayüzde değiştirdiğimiz ad sessizce "Kitapçı — Terraform"a döndü. Karo kimlikleri ise korundu ve alarm karosuna bağlı kaldı. Sağlayıcı, adı değişmeyen karoların kimliğini taşıyor.

Bundan çıkan kural, belgelerin de söylediği gibi: **bir dashboard'u ya tamamen Terraform'la ya tamamen arayüzden yönetin.** İkisini karıştırırsanız arayüzdeki emek bir sonraki `apply`'da kaybolur. Bir de: alarm bağlı bir karonun adını değiştirmeyin. Yeni ad yeni bir kimlik demek, alarm da eski kimlikle birlikte düşer.

## 18.9 Var olanı Terraform'a almak

Çoğu ekip Terraform'a sıfırdan başlamaz. Arayüzde aylardır kurulmuş dashboard'ları ve alarmları vardır. ClickStack'in arayüzü bunun için **Team settings → Terraform export** sayfasını sunuyor. Sayfa **Experimental** olarak işaretli:

![Terraform export sayfası: dışa aktarılacak nesne türleri ve Download import file düğmesi](gorseller/bolum-18/04-terraform-export.png)

Hangi nesne türlerini istediğinizi seçip **Download import file** düğmesine basıyorsunuz. İnen `hyperdx-import.tf` dosyasında iki şey var: bir sağlayıcı tanımı ve her nesne için bir Terraform `import` bloğu. Dosyanın başındaki uzun açıklama kendi başına okunmaya değer. Öne çıkan uyarılar şunlar:

- Sağlayıcının ClickStack kaynakları alpha aşamasında, her özelliği modellemiyor. Dashboard yapılandırması bütün olarak geri yazıldığı için, üretilen yapılandırmada eksik kalan bir şey `apply` sırasında silinir.
- API adresi, dosyayı indiren tarayıcının adresinden alınıyor (bizde `http://localhost:8080/api`). Terraform'u başka bir makinede çalıştıracaksanız değiştirin.
- Dışa aktarmayı tekrarlamak yalnızca yenileri değil her şeyi yeniden üretiyor. Eski dosyayı silmeden yenisini eklerseniz Terraform aynı adresleri iki kez görür ve bütün planı reddeder.

Dosyayı boş bir klasöre koyup yönergesini izledik:

```bash
export CLICKSTACK_API_KEY=<kişisel-erişim-anahtarınız>   # 18.1'deki Dikkat kutusunu hatırlayın
terraform init
terraform plan -generate-config-out=generated.tf
```

Terraform her nesneyi okudu ve karşılığı olan yapılandırmayı `generated.tf` dosyasına yazdı (bizde 12 kaynak, yaklaşık 33 KB). Ardından aynı klasörde tekrar `terraform plan` çalıştırdık:

```text
Plan: 12 to import, 0 to add, 0 to change, 0 to destroy.
```

"0 to change" önemli: üretilen yapılandırma sunucudaki durumla birebir eşleşiyor. `terraform apply` çalıştırırsanız nesneler hiçbir şey değişmeden Terraform'un yönetimine geçer. Biz bu denemede `apply` yapmadık, klasörü sildik.

Bu yolla arayüzde emek verilmiş dashboard'ları kaybetmeden kod olarak yönetmeye geçebilirsiniz. Önerimiz: üretilen dosyayı olduğu gibi bırakmayın. Kimlikleri sabit yazılmış alarm bağlantılarını `tile_ids` başvurularıyla değiştirin. Dosyanın kendi açıklaması da bunu istiyor.

## 18.10 Kurum anahtarları ve kapsam

Bir CI hattının kişisel anahtarınızla çalışması iyi bir fikir değil. Siz takımdan ayrıldığınızda hat durur, hattın yaptığı her değişiklik de sizin adınıza kaydedilir. **Organization API keys** bölümündeki **Create API key** düğmesi takıma ait bir anahtar oluşturuyor:

![Create API key penceresi: açıklama, süre ve yalnızca External API'ye izin veren kısıtlama](gorseller/bolum-18/03-kurum-anahtari.png)

Pencerede üç seçim var:

- **Description:** Anahtarın ne için olduğu. Listede bu görünür, bu yüzden anlamlı bir ad verin.
- **Expires:** 30 gün, 1 yıl ya da hiç. Süresi dolan anahtar kendiliğinden geçersiz olur.
- **Restrict where this key can be used:** İşaretlenirse anahtarın hangi kapıdan girebileceğini seçersiniz: **MCP server**, **External API** ya da ikisi.

**Create**'e bastığınızda anahtar bir kez gösterilir: "Copy this key now. You won't be able to see it again." Kurum anahtarları `hdx_` önekiyle başlıyor. Biz ilk denemede pencereyi kopyalamadan kapattık ve anahtarı kaybettik. Tek çare anahtarı iptal edip (**Revoke**) yenisini oluşturmaktı. Kopyalamadan **Done**'a basmayın.

Yalnızca **External API** seçili bir anahtarla iki kapıyı da denedik:

```text
REST:  ["Logs","Traces","Metrics","Sessions"]
MCP:   {"message":"This API key is limited to the External API"} [HTTP 403]
```

Yalnızca **MCP server** seçili bir anahtar da tersini yaptı. REST isteği `403` ve `This API key is limited to MCP` yanıtını aldı. Anahtarı iptal ettikten sonra REST isteği `401` aldı. Liste, her anahtarın en son ne zaman kullanıldığını da gösteriyor. Kullanılmayan anahtarları bulup temizlemek için işe yarar.

> **Dikkat:** Kapsam, anahtarın **hangi kapıdan** girebileceğini belirler, içeride **neler yapabileceğini** değil. Yalnızca MCP'ye izinli kurum anahtarıyla MCP üzerinden bir dashboard oluşturup sonra silebildik. Kurulumumuzda salt okunur bir anahtar türü yoktu. Bir anahtarı kime ya da hangi araca verirseniz, o araç dashboard, alarm ve kaynakları silebilecek demektir.

## 18.11 MCP: yapay zekâ asistanları için kapı

**MCP** (Model Context Protocol), yapay zekâ asistanlarının dış araçlara bağlanmak için kullandığı açık bir protokol. Bir asistan MCP sunucusuna bağlandığında, sunucunun sunduğu araçların listesini alır. Sohbet sırasında hangi aracı hangi parametrelerle çağıracağına kendisi karar verir. ClickStack'in içinde böyle bir sunucu hazır geliyor. Asistana "son on beş dakikada hangi servis yavaşladı?" diye sorduğunuzda, asistan bu soruyu ClickStack araçlarına yapılan çağrılara çeviriyor.

Belgelere göre MCP sunucusu açık kaynak ClickStack'te arayüz adresinin `/api/mcp` yolunda çalışıyor. Taşıma yöntemi Streamable HTTP, kimlik doğrulama Bearer anahtarla. **Team settings → AI agents** sayfası, yaygın asistanlar için kurulum komutlarını hazır veriyor:

![AI agents sayfası: npx ile otomatik kurulum ve Claude Code için hazır komut](gorseller/bolum-18/05-yapay-zeka-ajanlari.png)

Claude Code için sayfanın verdiği komut şu (anahtar maskeli):

```bash
claude mcp add clickstack --transport http http://localhost:8080/api/mcp --header "Authorization: Bearer <anahtar>"
```

Sayfanın en üstündeki `npx @hyperdx/cli mcp install` komutu ise birkaç asistanı birden yapılandırmayı öneriyor. npm'deki güncel sürümü 0.9.3. Bu komutlar asistanınızın ayar dosyalarını değiştirdiği için biz asistan tarafındaki kurulumu çalıştırmadık. Sunucu tarafını ise doğrudan, curl ile konuşarak inceledik. Bir asistanın arka planda yaptığı da tam olarak bu.

### Sunucuyla elle konuşmak

`mcp.sh`, MCP'nin JSON-RPC mesajlarını curl ile gönderiyor. Yanıt Server-Sent Events biçiminde geliyor, JSON `data:` satırında duruyor. Betik o satırı ayıklıyor. İlk mesaj her zaman `initialize`:

```bash
./mcp.sh initialize | jq -c '.result.serverInfo | {name,version}'
```

```text
{"name":"clickstack","version":"2.49.0-beta"}
```

Yanıtta sunucunun asistana verdiği uzun bir yönerge (`instructions`) da var. Yönerge, hangi soru için hangi aracın seçileceğini anlatıyor ve ham SQL'i son çare olarak gösteriyor. Sunucu yanıtta `Mcp-Session-Id` başlığı göndermedi. Yani oturum tutmuyor, her istek kendi başına değerlendiriliyor. `mcp.sh` bu yüzden her çağrıda `initialize` göndermeden doğrudan istediği yöntemi çağırabiliyor.

Araç listesi:

```bash
./mcp.sh tools/list | jq '.result.tools | length'
```

```text
34
```

34 aracı işlevlerine göre gruplayalım:

| Grup | Örnek araçlar |
|---|---|
| Keşif | `clickstack_list_sources`, `clickstack_describe_source`, `clickstack_list_metrics` |
| Sorgu | `clickstack_service_health`, `clickstack_timeseries`, `clickstack_table`, `clickstack_search` |
| Analiz | `clickstack_event_patterns`, `clickstack_event_deltas`, `clickstack_emerging_signals`, `clickstack_trace_waterfall` |
| Yönetim | `clickstack_save_dashboard`, `clickstack_save_alert`, `clickstack_save_webhook`, `clickstack_delete_dashboard` |
| Son çare | `clickstack_sql` |

Okuma araçları `readOnlyHint: true` ile işaretli. Yönetim araçları ise oluşturma, güncelleme ve silme yapıyor. Sunucu ayrıca üç hazır istem (prompt) sunuyor: `create_dashboard`, `dashboard_examples` ve `query_guide`.

Bir okuma aracını çağıralım. `clickstack_service_health`, bir trace kaynağındaki her servisin istek sayısını, hata oranını ve gecikme yüzdeliklerini tek çağrıda getiriyor:

```bash
./mcp.sh tools/call clickstack_service_health \
  '{"sourceId":"6b2857f051d68201b77932a8","startTime":"2026-12-21T05:05:56Z"}' \
  | jq -r '.result.content[0].text'
```

Yanıtın bir parçası:

```json
{
  "rank": 1,
  "service": "katalog",
  "flags": [],
  "summary": "No absolute threshold crossed (no comparison window): error rate 0.00%, p95 1027.67ms.",
  "current": {
    "requests": 479,
    "throughputPerMin": 31.93,
    "errors": 0,
    "errorRate": 0,
    "p50Ms": 6.66,
    "p95Ms": 1027.67,
    "p99Ms": 1351.69
  }
}
```

Araç varsayılan olarak dünkü aynı saatlerle karşılaştırma yapmaya çalışıyor. Bizim kurulumumuzda dün veri olmadığı için `comparisonNote` alanında bunu açıkça söyledi. Yalnızca mutlak eşiklere (örneğin %5'in üzerinde hata oranı) baktı. Dikkat ederseniz `web` servisinde 18.5'te gördüğümüz 404'ler burada hata olarak sayılmadı. Araç varsayılan olarak yalnızca sunucu span'lerine bakıyor, 404'ler ise istemci span'lerindeydi.

### Ham SQL ne kadar serbest?

`clickstack_sql`, ClickHouse'ta doğrudan SQL çalıştırıyor. Bir asistanın veritabanında ne kadar ileri gidebileceğini görmek için denedik:

```text
SELECT currentUser(), version()           →  default, 26.10.3.7
CREATE TABLE default.mcp_deneme ...       →  Cannot execute query in readonly mode.
SELECT 1 SETTINGS readonly = 0            →  Cannot modify 'readonly' setting in readonly mode.
SELECT getSetting('readonly')             →  2
```

Sorgular `readonly = 2` ayarıyla çalışıyor. Yazma sorguları reddediliyor, bu ayarı sorgunun içinden gevşetmek de mümkün değil. Okuma ise serbest. Sorgular, arayüzdeki bağlantının ClickHouse kullanıcısıyla çalışıyor (bizim kurulumumuzda `default`). Bu kullanıcının okuyabildiği her şeyi asistan da okuyabiliyor. `system.users` tablosu buna dahil. Bölüm 15'te arayüz için ayrı ve yetkisi sınırlı bir ClickHouse kullanıcısı açmanın nedenlerinden biri de buydu.

> **Dikkat:** MCP sunucusu yalnızca okumuyor. Yönetim araçlarıyla dashboard, alarm, webhook ve kaynak oluşturup silebiliyor. 18.10'da gördüğümüz gibi, yalnızca MCP'ye izinli bir anahtar da bu araçların hepsini kullanabiliyor. Asistanların çoğu bir aracı çağırmadan önce onay ister. Silme ve değiştirme araçlarının çağrılarını okumadan onaylamayın.

## 18.12 Hangisini ne zaman?

| İhtiyaç | Önerilen kapı |
|---|---|
| Dağıtımdan sonra hata sayısına bakmak, alarmları susturmak | REST API, kurum anahtarı (yalnız External API), CI hattında |
| Dashboard ve alarmları birden çok ortamda aynı tutmak | Terraform; var olanlar için Terraform export |
| Arıza anında soru sorarak veriyi keşfetmek | MCP, kişisel anahtarla, onaylı araç çağrılarıyla |
| Tek seferlik bir dashboard | Arayüz |

## Temizlik

Terraform'un kurduğu üç nesneyi kaldırmak için:

```bash
cd terraform
terraform destroy
```

```text
clickhouse_clickstack_alert.hata_artisi: Destruction complete after 0s
clickhouse_clickstack_webhook.alici: Destruction complete after 0s
clickhouse_clickstack_dashboard.kitapci: Destruction complete after 0s
Destroy complete! Resources: 3 destroyed.
```

Alarm önce silindi. Belgelere göre bir alarm bağlıyken webhook silinemiyor, Terraform da sırayı buna göre kurdu.

API ile kurduğumuz dashboard'u silmek için:

```bash
cd ..
ID=$(./api.sh GET dashboards | jq -r '.data[] | select(.name == "Kitapçı — API ile oluşturuldu") | .id')
./api.sh DELETE "dashboards/$ID"
```

Denediğiniz kurum anahtarlarını **Team settings → API keys** sayfasından **Revoke** ile iptal edin. Bölüm 19'da kurulumu bu haliyle kullanmaya devam edeceğiz. `API_PORTU=8000` ile açtığımız port yerel olduğu için kapatmanız gerekmiyor.

## Özet

- ClickStack'i kodla yönetmenin üç kapısı var: REST API (v2), Terraform sağlayıcısı ve MCP sunucusu. Üçü de **Personal access key** ya da **kurum anahtarıyla** açılıyor. Veri gönderme anahtarı (Ingestion API key) bunların hiçbirini açmıyor.
- REST API arka uçta `8000/api/v2` adresinde. Arka uç portu açık değilse aynı API'ye arayüz üzerinden `8080/api/api/v2` ile ulaşılıyor, çünkü arayüz `/api` önekini bir kez siliyor. MCP de aynı mantıkla `/api/mcp` adresinde.
- `charts/series` grafik verisi, `search` ham kayıt döndürüyor. Sayılar metin olarak geliyor, süre nanosaniye cinsinden. Zaman `charts/series`'te milisaniye, `search`'te ISO 8601 biçiminde.
- Dashboard'ları JSON dosyasından kurarken önce `validate` uç noktasıyla doğrulayın, sonra adına göre güncelleyen ya da oluşturan idempotent bir betik kullanın.
- Terraform sağlayıcısı (3.53.0) kendi sunucunuzdaki ClickStack'i yalnızca adres ve anahtarla yönetiyor. Karo alarmları karoları `tile_ids` haritasından adıyla buluyor. Arayüzde yapılan değişiklikleri Terraform görmüyor ve bir sonraki `apply`'da üzerine yazıyor.
- **Terraform export** sayfası var olan nesneleri Terraform'a aktarmayı sağlıyor. Ürettiği yapılandırma sunucuyla birebir eşleşti.
- Terraform sağlayıcısı `CLICKSTACK_API_KEY` değişkenini kişisel erişim anahtarı olarak okuyor. Kitaptaki veri gönderme anahtarıyla karıştırırsanız `401` alırsınız.
- Kurum anahtarlarının kapsamı hangi kapıdan girileceğini belirliyor, yetkiyi sınırlamıyor. Anahtar bir kez gösteriliyor.
- MCP sunucusu 34 araç sunuyor. Ham SQL salt okunur, ama okuma bağlantı kullanıcısının yetkisi kadar geniş. Yönetim araçları silme de yapabiliyor.

## Kendinizi sınayın

1. Bir CI hattı için anahtar seçiyorsunuz. Neden kişisel erişim anahtarınızı değil de bir kurum anahtarını kullanırsınız? Anahtarda hangi ayarları seçersiniz?
2. Şirketinizde ClickStack'in yalnızca arayüz adresi (`https://gozlem.sirket.com`) dışarı açık. REST API'ye ve MCP sunucusuna hangi adreslerden ulaşırsınız? Neden?
3. `charts/series` yanıtında `"series_0.data": "630"` görüyorsunuz. Bu değerle `jq` içinde toplama yapmaya çalıştığınızda ne olur? Neden metin olarak geliyor?
4. Bir ekip arkadaşınız Terraform ile yönetilen bir dashboard'a arayüzden yeni bir karo ekledi. `terraform plan` "No changes" diyor. Bir hafta sonra başka biri dosyada küçük bir değişiklik yapıp `apply` çalıştırıyor. Yeni karoya ne olur?
5. Bir yapay zekâ asistanına yalnızca MCP'ye izinli bir kurum anahtarı verdiniz. Asistan ClickHouse'ta tablo silebilir mi? Bir dashboard'u silebilir mi? Neden?
