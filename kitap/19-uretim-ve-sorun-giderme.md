# Bölüm 19 — Üretime Hazırlık ve Sorun Giderme

Kitabın başından beri ClickStack'i kurduk, ona veri gönderdik, aradık, dashboard ve alarm kurduk, güvenliğini sıkılaştırdık. Bu son bölüm, işin daha az göz önünde olan tarafıyla ilgili: sistemi düzgünce durdurmak, gerçekten sağlıklı olup olmadığını bilmek, yedek almak ve bir felaketten sonra geri dönebilmek, sürüm yükseltmek ve bir şey ters gittiğinde nereye bakacağını bilmek.

Bu konular belgelerin üretim sayfasında yer almıyor. O sayfa ağ güvenliğine, oturum anahtarına, ClickHouse kullanıcılarına ve saklama süresine odaklanıyor. Bu bölümdeki her iddiayı bu yüzden kendi denemelerimize dayandırdık. Ana kurulumumuzu riske atmamak için çoğu denemeyi ayrı, geçici bir all-in-one container'ında yaptık.

**Bu bölümde:**

- All-in-one container'ının neden veri kaybederek kapandığını ve bunun nasıl önleneceğini,
- Collector'ın tamponunun ClickHouse kesintilerinde nasıl davrandığını,
- Uçtan uca bir sağlık kontrolü yazmayı,
- MongoDB ve ClickHouse'u birlikte yedekleyip boş bir kuruluma geri yüklemeyi,
- Sürüm yükseltmeyi,
- Sorun giderirken nereye bakacağınızı öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-19-uretim/`

## 19.1 All-in-one düzgün kapanmıyor

Bölüm 8'de ve Bölüm 15'te bir şey dikkatimizi çekmişti: `docker stop clickstack` yaklaşık 10 saniye sürüyor ve container 137 koduyla kapanıyordu. 137, sürecin SIGKILL ile, yani zorla öldürüldüğünü gösterir. Bunun nedenini bulmak için container'ın içindeki süreçlere baktık:

```bash
docker exec clickstack ps -eo pid,ppid,args
```

```text
PID   PPID  COMMAND
    1     0 sh /etc/local/entry.sh
    8     1 clickhouse-server --config-file=/etc/clickhouse-server/config.xml
    9     1 mongod --quiet --dbpath /data/db
  331     1 /usr/local/bin/opampsupervisor --config /etc/otel/supervisor-data/supervisor-runtime.yaml
  350     1 node ./node_modules/.bin/concurrently --kill-others-on-fail --names=API,APP,ALERT-TASK ...
  494   331 /otelcontribcol --config /etc/otel/supervisor-data/effective.yaml ...
```

Container'ın ilk süreci (PID 1) bir kabuk betiği. Betik ClickHouse'u, MongoDB'yi, Collector'ı ve uygulamayı arka planda başlatıyor, sonra `wait -n` ile birinin bitmesini bekliyor. `docker stop` ise SIGTERM sinyalini yalnızca PID 1'e gönderiyor. Bu kabuk sinyali yakalamıyor ve alt süreçlere de iletmiyor. Linux'ta PID 1'e gelen ve yakalanmayan bir sinyal yok sayılır. Docker 10 saniye bekliyor, sonra her şeyi SIGKILL ile öldürüyor.

Bunun bir bedeli var mı? Ölçtük. Geçici bir container'a saniyede yaklaşık 110 log kaydı gönderirken `docker stop` çalıştırdık. Collector'ın `200 OK` ile kabul ettiği kayıtları, yeniden başlattıktan sonra ClickHouse'ta saydık. Aynı denemeyi üç yöntemle, her birini iki kez yaptık:

| Yöntem | `docker stop` süresi | Çıkış kodu | Kabul edilen → ClickHouse'a ulaşan | MongoDB |
|---|---|---|---|---|
| Varsayılan | 10,4 sn | 137 | 1405 → 1308 ve 1762 → 1549 | "Detected unclean shutdown" |
| `docker run --init` | 0,3 sn | 143 | 339 → **0** | "Detected unclean shutdown" |
| `kapanis.sh` sarmalayıcısı | 3,8 ve 3,3 sn | 0 | 383 → 383 ve 651 → 651 | Temiz |

Varsayılan durumda gönderen tarafın "başarılı" saydığı kayıtların %7 ile %12'si hiç yazılmadı. MongoDB her açılışta temiz kapanmadığını fark edip son kontrol noktasından kurtarma yaptı:

```text
W STORAGE  [initandlisten] Detected unclean shutdown - /data/db/mongod.lock is not empty.
W STORAGE  [initandlisten] Recovering data from the last clean checkpoint.
```

İnternette bu tür sorunlar için sık önerilen `--init` seçeneği durumu daha da kötüleştirdi. `--init`, PID 1 olarak küçük bir başlatıcı (tini) koyuyor. Başlatıcı SIGTERM'i kabuğa iletiyor, kabuk hemen ölüyor. Kabuk ölünce başlatıcı da çıkıyor ve çekirdek container'daki her şeyi anında öldürüyor. Container 0,3 saniyede kapandı ve son üç saniyede kabul edilen kayıtların hiçbiri yazılmadı.

Neden son saniyeler? Collector'ın yapılandırmasında verinin nasıl toplandığına baktık:

```yaml
batch:
    send_batch_size: ${env:HYPERDX_OTEL_BATCH_SEND_BATCH_SIZE:-10000}
    timeout: ${env:HYPERDX_OTEL_BATCH_TIMEOUT:-5s}
```

Collector kayıtları ClickHouse'a tek tek değil, toplu olarak yazıyor. Bir toplu iş ya 10.000 kayda ulaşınca ya da 5 saniye dolunca gönderiliyor. Bu sırada veri yalnızca bellekte duruyor. Süreç öldürülürse bellekteki parti de gidiyor.

### Çözüm: bileşenleri sırayla durduran bir sarmalayıcı

İmajın giriş betiğini değiştiremeyiz, ama önüne kendi betiğimizi koyabiliriz. `kapanis.sh` PID 1 olarak çalışıyor ve asıl giriş betiğini alt süreç olarak başlatıyor. SIGTERM geldiğinde bileşenleri doğru sırayla durduruyor:

```sh
sh /etc/local/entry.sh &
GIRIS=$!

kapat() {
  trap '' TERM INT
  echo "[kapanis] SIGTERM alındı, bileşenler sırayla durduruluyor"
  pkill -TERM -f '^/usr/local/bin/opampsupervisor'
  bekle '^/otelcontribcol' 30
  pkill -TERM -f 'node_modules/.bin/concurrently'
  bekle '^node ' 20
  pkill -TERM -f '^clickhouse-server'
  pkill -TERM -f '^mongod'
  bekle '^clickhouse-server' 60
  bekle '^mongod' 30
  echo "[kapanis] tamamlandı"
  exit 0
}
trap kapat TERM INT
wait "$GIRIS"
```

Sıranın mantığı şu:

1. **Önce Collector.** Yeni veri almayı bırakıyor, bellekteki partiyi ClickHouse'a yazıyor. ClickHouse bu sırada hâlâ ayakta olmalı.
2. **Sonra arayüz ve API.**
3. **En son ClickHouse ve MongoDB.** İkisi de diske yazmayı bitirip düzgünce kapanıyor.

`bekle` fonksiyonu bir sürecin bitmesini belirli bir süreye kadar bekliyor. Böylece bir bileşen takılırsa betik sonsuza kadar asılı kalmıyor. Bir bileşen kendiliğinden çökerse giriş betiği bitiyor ve `wait` dönüyor. Bu durumda sarmalayıcı aynı kodla çıkıyor, yani imajın kendi davranışı korunuyor.

Sarmalayıcıyı kullanmak için container'ı üç ek seçenekle oluşturuyoruz:

```bash
docker run ... \
  --stop-timeout 90 \
  -v "$PWD/kapanis.sh:/etc/local/kapanis.sh:ro" \
  --entrypoint sh \
  clickhouse/clickstack-all-in-one:2.49.0 /etc/local/kapanis.sh
```

`--stop-timeout 90`, Docker'a SIGKILL göndermeden önce 90 saniye beklemesini söylüyor. Sarmalayıcıya yeterli zaman tanımak için gerekli. Bölüm 3'teki `baslat.sh` betiğine bunun için bir seçenek ekledik. Bölüm 13 ve 18'deki gibi container'ı silip yeniden oluşturuyoruz:

```bash
cd ornekler/bolum-03-ilk-kurulum
docker rm -f clickstack
WEBHOOK_HOSTNAME_ALLOWLIST=webhook-alici API_PORTU=8000 GUVENLI_KAPANIS=1 ./baslat.sh
```

> **Dikkat:** `docker rm -f` container'ı SIGKILL ile durdurur. Sarmalayıcı kurulduktan sonra container'ı silmeden önce `docker stop clickstack` çalıştırın.

Ana kurulumda, Bölüm 9'daki ajan veri göndermeye devam ederken denedik:

```bash
docker stop clickstack
docker logs clickstack 2>&1 | grep kapanis
```

```text
[kapanis] SIGTERM alındı, bileşenler sırayla durduruluyor
[kapanis]   ^/otelcontribcol: 1 sn
[kapanis]   ^node : 1 sn
[kapanis]   ^clickhouse-server: 1 sn
[kapanis]   ^mongod: 0 sn
[kapanis] tamamlandı
```

Kapanış 3,4 saniye sürdü, çıkış kodu 0 oldu. Yeniden açılışta MongoDB günlüğünde "unclean shutdown" uyarısı yoktu.

> **Not:** Bölüm 15'teki ayrık Compose kurulumunda bu sorun yok. Orada her bileşen kendi container'ında, kendi süreciyle PID 1 olarak çalışıyor ve SIGTERM'i doğrudan alıyor. O kurulumda `docker compose stop` 3,5 saniye sürmüştü. Sarmalayıcı, all-in-one kullanmaya devam etmek zorunda olanlar için bir yama.

## 19.2 ClickHouse kısa süre giderse ne olur?

Bir başka soru: ClickHouse bir süre yanıt veremezse Collector'a gelen veri ne olur? Geçici container'da ClickHouse sürecini `SIGSTOP` ile dondurduk. Süreç ölmüyor, yalnızca duruyor; takılmış bir veritabanını böyle taklit ettik. Sonra bir log kaydı gönderdik:

```text
OTLP log gönderimi: [200] 0.000821s
```

Collector kaydı hemen kabul etti. Yaklaşık 100 saniye sonra ClickHouse'u `SIGCONT` ile çözdük. Kayıt kısa bir süre sonra tabloda belirdi. Collector'ın ClickHouse'a yazan bölümünün (exporter) ayarları bunu açıklıyor:

```yaml
retry_on_failure:
    enabled: true
    initial_interval: 5s
    max_elapsed_time: 300s
    max_interval: 30s
```

Başarısız bir yazma 5 saniyeden başlayıp 30 saniyeye kadar artan aralıklarla, toplam 5 dakika boyunca yeniden deneniyor. Bekleyen veri bellekteki bir kuyrukta tutuluyor. Bundan iki sonuç çıkıyor:

- ClickHouse'un 5 dakikadan kısa kesintileri veri kaybettirmiyor.
- Kesinti 5 dakikayı aşarsa ya da Collector bu sırada yeniden başlarsa kuyruktaki veri kayboluyor. Gönderen taraf `200 OK` aldığı için bundan haberdar olmuyor.

## 19.3 "Healthy" yeterli değil

All-in-one imajının kendi sağlık kontrolü şöyle tanımlı:

```bash
docker image inspect clickhouse/clickstack-all-in-one:2.49.0 --format '{{json .Config.Healthcheck}}'
```

```text
{"Test":["CMD-SHELL","curl -f http://localhost:8080/api/health || exit 1"],"Interval":30000000000,...}
```

Kontrol yalnızca arayüzün `/api/health` adresine bakıyor. ClickHouse, MongoDB ve Collector bu kontrolün dışında. ClickHouse'u dondurduğumuz deneme sırasında bunu da gözledik. ClickHouse yaklaşık 100 saniye donukken:

```text
{"data":"OK","version":"2.49.0","ip":"172.17.0.1","env":"production"} [200]
docker sağlık durumu: healthy
```

Container "healthy" görünüyordu ve Collector veri kabul ediyordu. Oysa hiçbir şey ClickHouse'a yazılamıyor, arama ekranı da sonuç getiremiyordu.

Gerçek sağlık, verinin girişten aramaya kadar bütün yolu geçebilmesidir. `saglik.sh` bunu dört adımda sınıyor:

1. **Arayüz:** `/api/health` yanıt veriyor mu?
2. **ClickHouse:** `/ping` yanıt veriyor mu? (8123 portuna erişebiliyorsanız)
3. **Collector:** OTLP portu anahtarsız bir isteğe `401` veriyor mu? `401` hem portun açık olduğunu hem de anahtarın denetlendiğini gösterir.
4. **Uçtan uca:** Benzersiz bir "nabız" log'u gönderiyor ve Bölüm 18'deki arama API'siyle bu kaydı arıyor. Kayıt belirli bir süre içinde bulunamazsa hata veriyor.

Betik veri gönderme anahtarına ve kişisel erişim anahtarına ihtiyaç duyuyor. Ana kurulumda çalıştırdık:

```bash
export CLICKSTACK_API_KEY=<ingestion-api-key>
export CLICKSTACK_ERISIM_ANAHTARI=<personal-access-key>
CLICKHOUSE_ADRES=http://localhost:8123 ./saglik.sh
```

```text
ClickStack sağlık kontrolü (2026-12-21T05:45:29Z)
  arayuz       TAMAM  sürüm 2.49.0
  clickhouse   TAMAM  /ping
  collector    TAMAM  OTLP portu açık, anahtar denetleniyor
  uctan-uca    TAMAM  nabız log'u 4 sn içinde aranabilir oldu
Sonuç: sağlıklı
```

Aynı betiği ClickHouse'u dondurduğumuz geçici container'a karşı çalıştırdık:

```text
ClickStack sağlık kontrolü (2026-12-21T05:45:39Z)
  arayuz       TAMAM  sürüm 2.49.0
  collector    TAMAM  OTLP portu açık, anahtar denetleniyor
  uctan-uca    HATA   nabız log'u 20 sn içinde görünmedi
Sonuç: SORUN VAR
```

Betik 1 koduyla çıktı. Docker ise aynı anda hâlâ "healthy" diyordu.

Betik REST API'ye arayüz portu üzerinden (`/api/api/v2`) ulaşıyor, yani 8000 portunun açık olmasını gerektirmiyor. Çıkış koduna bakan herhangi bir izleme aracına bağlanabilir. En basit hâliyle cron ile birkaç dakikada bir çalıştırıp hata durumunda bildirim gönderebilirsiniz. Betiği ClickStack'in çalıştığı makinede değil, başka bir makinede çalıştırın. Makinenin kendisi çöktüğünde haber verecek olan da bu kontroldür.

Nabız log'ları `saglik-kontrolu` servis adıyla ClickStack'e yazılır. Her birinin gövdesinde, betiğin aradığı benzersiz bir kimlik var:

![Arama ekranında saglik-kontrolu servisinin dört nabız log'u](gorseller/bolum-19/01-nabiz-loglari.png)

Arama ekranında bunları görmek istemezseniz filtreleyebilirsiniz. Saklama süresi dolunca kendiliğinden silinirler.

> **İpucu:** Bölüm 13'te alarm koşulları arasında **Below (<)** seçeneğini görmüştük. Önemli bir servisin log sayısı için "5 dakikada 1'in altına düşerse" gibi bir alarm kurarsanız, uygulamanın kendisi sessizleştiğinde de haberiniz olur. `saglik.sh` ClickStack'in, bu alarm ise uygulamanın sessizliğini yakalar.

## 19.4 Yedekleme: iki ayrı depo

Bir ClickStack kurulumunda veri iki ayrı yerde yaşar:

| Depo | İçindekiler | Kaybolursa |
|---|---|---|
| **ClickHouse** | Log, trace, metrik ve oturum kayıtları | Geçmiş telemetri gider |
| **MongoDB** | Kullanıcılar, takım, API anahtarları, kaynaklar, bağlantılar, dashboard'lar, kayıtlı aramalar, alarmlar, webhook'lar, alarm geçmişi | Bütün emek gider: hesaplar, anahtarlar, dashboard ve alarmlar |

Bölüm 16'da ClickHouse'u `BACKUP` komutuyla yedeklemiştik. MongoDB'yi ise hiç yedeklemedik. Oysa çoğu ekip için asıl değerli olan MongoDB'deki emek: aylar içinde kurulmuş dashboard'lar, ince ayarı yapılmış alarmlar. Telemetrinin büyük kısmı zaten birkaç hafta sonra saklama süresi dolunca siliniyor.

All-in-one imajında MongoDB'nin yedekleme aracı `mongodump` bulunmuyor. Sürüme baktığımızda imajın içindeki MongoDB'nin 4.0.5 olduğunu gördük:

```text
I CONTROL  [initandlisten] db version v4.0.5
```

Aracı imaja eklemek yerine resmî `mongo:5.0.32-focal` imajındaki `mongodump`'ı kullandık. Bu imaj Bölüm 15'teki Compose kurulumunda da kullanılıyor ve içinde 100.14.0 sürümlü veritabanı araçları var. Püf noktası `--network container:clickstack` seçeneği. Yedekleme container'ı bu seçenekle ClickStack container'ının ağ alanına katılıyor ve MongoDB'ye `localhost:27017` üzerinden ulaşıyor. Böylece MongoDB portunu dışarı açmak gerekmiyor:

```bash
docker run --rm --network container:clickstack mongo:5.0.32-focal \
  mongodump --uri mongodb://localhost:27017/hyperdx --archive --gzip > mongo.archive.gz
```

`yedekle.sh` iki yedeği tek komutta alıyor: önce bu `mongodump`'ı, sonra Bölüm 16'daki ClickHouse `BACKUP` komutunu. ClickHouse yedeğini container'ın dışına kopyalıyor ve içerideki kopyayı siliyor. Aynı diskte duran bir yedek, disk bozulduğunda yedeğiyle birlikte gider. Bölüm 16'da `BACKUP`'ın yazabileceği klasörü tanımlayan `yedek.xml` dosyasının container yeniden oluşturulunca kaybolduğunu görmüştük. Betik dosyayı gerektiğinde yeniden kopyalıyor:

```bash
./yedekle.sh
```

```text
1) MongoDB yedeği
   done dumping hyperdx.sessions (21 documents)
   done dumping hyperdx.dashboards (7 documents)
   done dumping hyperdx.savedsearches (1 document)
   done dumping hyperdx.webhooks (1 document)
   done dumping hyperdx.alerthistories (599 documents)
   done dumping hyperdx.users (4 documents)
   done dumping hyperdx.sources (4 documents)
   done dumping hyperdx.teams (1 document)
   ...
2) ClickHouse yedeği
   4d31077b-f079-4ff9-8ccd-bd6cc12065a6	BACKUP_CREATED
Yedek hazır: yedekler/20261221T060541Z
```

Bütün iş 6 saniyeden kısa sürdü. MongoDB arşivi 23 KB, ClickHouse arşivi 6 MB tuttu. Bizim kurulumumuz küçük. Gerçek bir kurulumda ClickHouse yedeği çok daha büyük olur, MongoDB yedeği ise çoğu zaman yine birkaç megabaytı geçmez.

> **Dikkat:** Betiği ilk yazdığımızda yedeklenen koleksiyonların listesi eksik çıktı: `sessions`, `connections`, `alerthistories` gibi adında "i" harfi geçen koleksiyonların hiçbiri görünmüyordu. Yedek tamdı, yalnızca listeyi süzen `grep` komutu yanılıyordu. Türkçe yerel ayarda (`tr_TR`) `[a-z]` aralığı "i" harfini kapsamıyor. Betikte `LC_ALL=C grep` kullanarak düzelttik. Türkçe bir sistemde betik yazarken bu tuzağa dikkat edin.

Yedekleme sıklığı için basit bir kural: MongoDB yedeğini sık alın. Küçük ve hızlı, kaybı en çok acıtan da o. ClickHouse yedeğini ise telemetrinin sizin için ne kadar değerli olduğuna göre planlayın. Yedekleri başka bir diske ya da bir nesne deposuna kopyalamayı unutmayın.

Bölüm 18'deki **Terraform export** ve REST API, dashboard ve alarmları kod olarak saklamanın ikinci bir yolunu sunuyor. Ama kullanıcıları, parolaları, API anahtarlarını ve alarm geçmişini kapsamıyor. Tam bir geri dönüş için MongoDB yedeği gerekiyor.

## 19.5 Felaket provası: boş bir kuruluma geri yüklemek

Denenmemiş bir yedek, yedek sayılmaz. Az önce aldığımız yedeği yepyeni, boş bir all-in-one container'ına geri yükledik. Senaryo şu: sunucu yandı, yeni bir makinede ClickStack'i sıfırdan kurdunuz ve arayüzde henüz hesap oluşturmadınız.

İlk denemede, Bölüm 16'daki gibi `RESTORE DATABASE default` komutunu çalıştırdık ve şu hatayı aldık:

```text
Code: 608. DB::Exception: ... The table has a different definition: CREATE TABLE default.otel_logs ...
comparing to its definition in the backup: CREATE TABLE default.otel_logs ... `OdemeYontemi` LowCardinality(String) MATERIALIZED ...
TTL toDateTime(Timestamp) + toIntervalDay(14) ... (CANNOT_RESTORE_TABLE)
```

Yeni kurulumda Collector, tabloları açılır açılmaz kendi varsayılan tanımıyla oluşturmuştu. Yedekteki tablolar ise Bölüm 16'da yaptığımız değişiklikleri taşıyordu: `OdemeYontemi` sütunu ve 14 günlük saklama süresi. ClickHouse farklı tanımlı bir tablonun üzerine yükleme yapmayı reddetti. Bu iyi bir davranış, ama geri yüklemeyi bir adım uzatıyor.

İkinci bir ayrıntı da sırayla ilgili. MongoDB'yi önce yüklediğimizde takım geri geldi ve Collector yarım dakika içinde yapılandırmasını alıp tablolara kendi metriklerini yazmaya başladı. Tablolar artık boş değildi.

`geri-yukle.sh` bu iki dersi uyguluyor:

1. Önce kurulumun gerçekten boş olduğunu, yani henüz bir takım olmadığını doğruluyor. Takım varsa hiçbir şeye dokunmadan duruyor.
2. ClickHouse'taki tabloların boş olduğunu doğruluyor ve bu boş tabloları kaldırıyor. Önce tablolar arasında veri taşıyan görünümleri (materialized view), sonra tabloları.
3. ClickHouse yedeğini yüklüyor. Tablolar yedekteki tanımlarıyla, değişiklikler dahil geri geliyor.
4. En son MongoDB yedeğini yüklüyor.

Provayı bu betikle baştan yaptık. Önce boş bir all-in-one başlattık. Ana kurulumla çakışmasın diye farklı portlar kullandık ve veri klasörü bağlamadık, çünkü bu bir deneme:

```bash
docker run -d --name felaket-deneme \
  -p 127.0.0.1:38080:8080 -p 127.0.0.1:38318:4318 \
  clickhouse/clickstack-all-in-one:2.49.0
until [ "$(docker inspect -f '{{.State.Health.Status}}' felaket-deneme)" = healthy ]; do sleep 2; done
```

Container 6 saniyede hazır oldu. Arayüzde hesap **oluşturmadan** yedeği yükledik:

```bash
cd ornekler/bolum-19-uretim
./geri-yukle.sh yedekler/20261221T060541Z felaket-deneme
```

```text
1) ClickHouse geri yükleniyor
   00d3fb15-6e16-4da7-99dd-5a2d69d16d6d	RESTORED
2) MongoDB geri yükleniyor
   2026-12-21T06:06:09.096+0000	641 document(s) restored successfully. 0 document(s) failed to restore.
Tamam. Tablo başına satır sayısı:
   ┌─table─────────────────────┬──satir─┐
1. │ hyperdx_sessions          │    129 │
2. │ otel_logs                 │  45463 │
3. │ otel_logs_kv_rollup_15m   │    796 │
4. │ otel_metrics_gauge        │ 213695 │
5. │ otel_metrics_histogram    │  83825 │
6. │ otel_metrics_sum          │ 755225 │
7. │ otel_traces               │  55051 │
8. │ otel_traces_kv_rollup_15m │   4284 │
   └───────────────────────────┴────────┘
```

Geri yükleme 7,6 saniye sürdü. Betiği aynı kuruluma ikinci kez çalıştırdığımızda, takım artık var olduğu için hiçbir şeye dokunmadan 1 koduyla durdu:

```text
Bu kurulumda zaten bir takım var. Geri yükleme yalnızca yeni ve boş bir kuruluma yapılır.
```

Geri yüklemenin hemen ardından çalıştırdığımız `saglik.sh` önce "SORUN VAR" dedi: Collector'ın OTLP portu cevap vermiyordu. Collector yapılandırmasını takım geri geldikten sonra arayüzden alıyor. MongoDB yüklendikten 29 saniye sonra port açıldı ve aynı kontrol "sağlıklı" sonucunu verdi. Geri yüklemeden sonra uygulamaların veri göndermeye başlamasını yarım dakika kadar bekleyin.

Ardından kontrol ettik:

- `otel_logs` tablosunda `OdemeYontemi` sütunu ve 14 günlük TTL yerindeydi. Tablo listesi ana kurulumla birebir aynıydı.
- Kitap boyunca kullandığımız hesapla ve parolayla giriş yapabildik.
- Bölüm 18'deki kişisel erişim anahtarı yeni kurulumda da çalıştı. Yedi dashboard'un ve iki alarmın hepsi listelendi.
- Eski veri gönderme anahtarı kabul edildi. `saglik.sh` yeni kurulumda "sağlıklı" sonucunu verdi:

```bash
CLICKSTACK_ADRES=http://localhost:38080 OTLP_ADRES=http://localhost:38318 ./saglik.sh
```

Yani yeni bir makineye hesaplar, anahtarlar, dashboard'lar, alarmlar ve telemetriyle birlikte taşınmak mümkün. Uygulamalarınızdaki anahtarları değiştirmeniz bile gerekmiyor.

> **İpucu:** Bu provayı yılda birkaç kez, gerçek yedeklerinizle yapın. Geri yüklemenin ne kadar sürdüğünü ölçün ve adımları yazılı tutun. Felaket anında ilk kez denenen bir prosedür çoğu zaman beklenmedik bir yerde takılır, bizim ilk denememiz gibi.

## 19.6 Sürüm yükseltme

ClickStack sık sürüm çıkarıyor. Docker Hub'daki etiketlere göre 2.45.0 (14 Kasım) ile 2.49.0 (14 Aralık) arasında dört sürüm ve tam bir ay var. Yükseltmeyi denemek için geçici bir container'ı iki sürüm geriden, 2.47.0 ile kurduk. Hesap oluşturduk, 255 log gönderdik ve API ile bir dashboard kurduk. Sonra şu sırayı izledik:

```bash
# 1) Yedek (denemede yalnızca MongoDB yedeğini aldık; gerçek bir yükseltmede ./yedekle.sh)
docker run --rm --network container:yukseltme-deneme mongo:5.0.32-focal \
  mongodump --uri mongodb://localhost:27017/hyperdx --archive --gzip > mongo-2.47.0.archive.gz

# 2) Düzgün durdurma (kapanis.sh sarmalayıcısıyla)
docker stop yukseltme-deneme        # 3,3 sn, çıkış kodu 0

# 3) Aynı disklerle yeni sürümü başlatma
docker rm yukseltme-deneme
docker run ... clickhouse/clickstack-all-in-one:2.49.0 ...
```

2.49.0, 7 saniyede "healthy" oldu. Kontrol ettiklerimiz:

- Hesapla giriş yapılabildi, dashboard yerindeydi.
- 255 log kaydının hepsi oradaydı.
- Eski veri gönderme anahtarı ilk denemede kabul edildi.
- ClickHouse'taki tablo listesi ve `otel_logs` tablosunun tanımı yükseltmeden önceki ile birebir aynıydı. İki sürümde de ClickHouse 26.10.3.7 kullanılıyor.

Bu deneme iki küçük sürüm arasındaydı ve sorunsuz geçti. Her yükseltmenin böyle olacağının garantisi değil. Bizim önerdiğimiz sıra şu:

1. Sürüm notlarını okuyun. Helm kullanıyorsanız şablonun `UPGRADE.md` dosyasını da okuyun (Bölüm 17).
2. `yedekle.sh` ile yedek alın.
3. Yeni sürümü önce bir deneme ortamında, mümkünse geri yüklenmiş bir yedek üzerinde çalıştırın.
4. Üretimde düzgün durdurun, yeni sürümü aynı disklerle başlatın.
5. `saglik.sh` ile doğrulayın.

Sürüm düşürmeyi (downgrade) denemedik. Yeni bir sürüm veritabanı yapısında değişiklik yapmışsa eski sürüm bu yapıyı tanımayabilir. Geri dönmeniz gerekirse en güvenli yol, yükseltmeden önce aldığınız yedeği eski sürüme geri yüklemektir.

> **Dikkat:** `latest` etiketini kullanmayın. Kitap boyunca sürümü `2.49.0` olarak sabitledik. `latest` kullanırsanız, sunucu yeniden başladığında imaj güncellenmişse farkında olmadan yükseltme yapmış olursunuz. Hem de yedek almadan.

## 19.7 Sorun giderirken nereye bakmalı?

### Günlükler

All-in-one container'ında her bileşen kendi günlük dosyasına yazıyor:

| Dosya | Bileşen |
|---|---|
| `/var/log/app.log` | Arayüz, API ve alarm görevi |
| `/var/log/otel-collector.log` | Collector ve OpAMP gözetmeni |
| `/var/log/mongod.log` | MongoDB |
| `/var/log/clickhouse.log` ve `/var/log/clickhouse-server/` | ClickHouse |

```bash
docker exec clickstack tail -50 /var/log/otel-collector.log
```

`docker logs clickstack` bu dosyaları göstermiyor, yalnızca giriş betiğinin birkaç satırını gösteriyor. Giriş betiği arayüzün ve ClickHouse'un günlük düzeyini `error` olarak ayarlıyor. Bu yüzden günlükler sessiz. Orada bir satır görüyorsanız genellikle önemlidir. `/var/log/mongod.log` her açılışta baştan yazılıyor, önceki çalışmanın günlüğü kayboluyor.

### ClickHouse'un kendi kayıtları

ClickHouse başarısız sorguları `system.query_log` tablosunda tutuyor. Arayüzde bir grafik hata veriyorsa ya da bir API çağrısı garip bir mesaj döndürüyorsa ilk bakılacak yer burası:

```sql
SELECT event_time, user, exception_code, substring(exception, 1, 70) AS hata
FROM system.query_log
WHERE type IN ('ExceptionWhileProcessing', 'ExceptionBeforeStart') AND event_date = today()
ORDER BY event_time DESC
LIMIT 4;
```

```text
   ┌──────────event_time─┬─user────┬─exception_code─┬─hata───────────────────────────────────────────────────────────────────┐
1. │ 2026-12-21 05:21:19 │ default │            164 │ Code: 164. DB::Exception: Cannot modify 'readonly' setting in readonly │
2. │ 2026-12-21 05:21:06 │ default │            164 │ Code: 164. DB::Exception: default: Cannot execute query in readonly mo │
3. │ 2026-12-21 05:15:06 │ default │             47 │ Code: 47. DB::Exception: Unknown expression or function identifier `ur │
4. │ 2026-12-21 05:15:02 │ default │             47 │ Code: 47. DB::Exception: Unknown expression or function identifier `ur │
   └─────────────────────┴─────────┴────────────────┴────────────────────────────────────────────────────────────────────────┘
```

Bu satırlar Bölüm 18'den tanıdık: üstteki ikisi MCP'nin salt okunur SQL denemelerimiz, alttaki ikisi tırnak hatası yaptığımız arama isteği. Arayüzden, API'den ya da MCP'den gelen her sorgu sonunda ClickHouse'a ulaşıyor ve hatası burada iz bırakıyor.

### Belirti → neden tablosu

Kitap boyunca karşılaştığımız sorunları belirtilerine göre topladık:

| Belirti | Olası neden | Bölüm |
|---|---|---|
| OTLP isteği `401` alıyor | Yanlış ya da yenilenmiş veri gönderme anahtarı; `authorization` başlığı eksik | 3 |
| OTLP portu bağlantıyı reddediyor | Henüz hesap oluşturulmadı; Collector yapılandırmasını hesaptan yaklaşık 30 sn sonra alıyor | 3, 15, 17 |
| Collector `200` döndü ama kayıt yok | Log'da `timeUnixNano` ve `observedTimeUnixNano` yok; container zorla durduruldu | 4, 19 |
| Python uygulamasından veri gelmiyor | gRPC isteği HTTP portuna gidiyor (`OTEL_EXPORTER_OTLP_PROTOCOL` eksik) | 6 |
| Node.js trace'lerinde bilgi eksik | ES modülü uygulamada enstrümantasyon geç yükleniyor | 7 |
| Ajan her yeniden başlamada eski log'ları tekrar gönderiyor | `file_log` alıcısında `start_at: beginning` var, `storage` yok | 8 |
| Nginx erişim log'u okunmuyor | Resmî imajda `access.log` aslında `/dev/stdout`'a giden bir kısayol | 9 |
| Türkçe bir kelime aramada bulunmuyor | Serbest metin aramasındaki `lower()` yalnızca ASCII harfleri küçültüyor | 10 |
| Sayısal karşılaştırma yanlış sonuç veriyor | Map'teki değerler metin, `:>` metin olarak karşılaştırıyor; aralık sözdizimi sayısal | 10 |
| Olay desenlerinde Türkçe metin bozuk | 2.49.0'da desen metninin görüntüsü bozuk, sayılar doğru | 11 |
| Sayaç grafiğinde değerler eksik | Kümülatif sayaçlarda her serinin ilk noktası düşüyor | 12 |
| Dashboard içe aktarma "Invalid input" diyor | Bir kutuda zorunlu alan eksik (ör. Markdown kutusunda `source`) | 12 |
| Webhook kaydedilemiyor: "private or reserved address" | SSRF koruması; `WEBHOOK_HOSTNAME_ALLOWLIST` gerekiyor | 13 |
| Alarmın saydığı değer gerçek değerden biraz düşük | Pencerenin son birkaç saniyesindeki veri henüz yazılmamış olabiliyor | 13 |
| Collector günlüğünde "text index block size" uyarısı | Collector'ın ClickHouse kullanıcısında `ALTER SETTINGS` yetkisi yok | 15, 17 |
| Saklama süresi ortam değişkeniyle değişmiyor | `RECONCILE_TABLE_TTL` kapalı ya da kullanıcıda `ALTER TTL` yetkisi yok | 16 |
| Belgelerdeki `MODIFY TTL` komutu hata veriyor | `TimestampTime` sütunu yalnızca oturum tablosunda var | 16 |
| Helm kurulumu "values from chart 1.x or 2.x" hatası veriyor | Belgeler eski şablon sürümünü anlatıyor | 17 |
| Yeniden kurulumdan sonra ClickHouse pod'u `CrashLoopBackOff` | Operatörün Keeper kimliğini tutan Secret silinmiş | 17 |
| REST API `404` veriyor | 8080 üzerinden `/api/api/v2` kullanılmalı ya da 8000 portu yayınlanmalı | 18 |
| Terraform `401` veriyor | `CLICKSTACK_API_KEY` değişkeninde veri gönderme anahtarı duruyor | 18 |
| Container "healthy" ama arama boş | Sağlık kontrolü yalnızca arayüze bakıyor; `saglik.sh` ile uçtan uca sınayın | 19 |
| MongoDB "Detected unclean shutdown" yazıyor | All-in-one zorla durduruldu; `kapanis.sh` kullanın | 19 |

## 19.8 Üretim kontrol listesi

Bölüm 15'teki listeyi kitabın geri kalanıyla tamamladık:

| Kontrol | Nerede? |
|---|---|
| All-in-one yerine ayrık bileşenler (Compose ya da Helm) mi kullanılıyor? | Bölüm 15, 17 |
| İmaj ve şablon sürümleri sabit mi? `latest` yok mu? | Bölüm 15, 17, 19 |
| Parolasız ya da varsayılan parolalı kullanıcı kaldı mı? | Bölüm 15, 17 |
| Collector ve arayüzün ClickHouse kullanıcıları ayrı ve kısıtlı mı? | Bölüm 15 |
| Arayüz HTTPS arkasında mı, yalnızca gereken portlar mı açık? | Bölüm 15 |
| Webhook hedefleri için yalnızca gerekli adlar izinli mi? | Bölüm 13 |
| Saklama süreleri veri türüne göre ayarlı mı, disk ihtiyacı hesaplandı mı? | Bölüm 16 |
| Sık filtrelenen alanlar için materyalize sütun düşünüldü mü? | Bölüm 16 |
| Kubernetes'te NetworkPolicy uygulanıyor ve deneyerek doğrulandı mı? | Bölüm 17 |
| CI ve otomasyon kişisel anahtar yerine süreli kurum anahtarı mı kullanıyor? | Bölüm 18 |
| Dashboard ve alarmlar kod olarak saklanıyor mu? | Bölüm 18 |
| Container düzgün kapanıyor mu? Çıkış kodu 0 mı? | Bölüm 19 |
| Uçtan uca sağlık kontrolü başka bir makineden çalışıyor mu? | Bölüm 19 |
| MongoDB **ve** ClickHouse yedekleniyor, yedekler başka bir yere kopyalanıyor mu? | Bölüm 19 |
| Geri yükleme provası yapıldı mı? | Bölüm 19 |
| Yükseltme önce deneme ortamında sınanıyor mu? | Bölüm 19 |

## Temizlik

Deneme container'larını (`durdurma-deneme`, `yukseltme-deneme`, `felaket-deneme`) denemeler bitince sildik. Kendi denemelerinizde de silin:

```bash
docker rm -fv felaket-deneme
```

`-v` seçeneği, imajın ClickHouse verisi için kendiliğinden oluşturduğu isimsiz volume'ü de siler. Onsuz bu volume diskte sahipsiz kalır.

`yedekler/` klasörü gerçek verilerinizi, kullanıcı parolalarının özetlerini ve API anahtarlarını içerir. `.gitignore`'a ekli. Paylaşmayın, ihtiyacınız kalmayınca silin. Ana kurulum `GUVENLI_KAPANIS=1` ile çalışmaya devam edebilir.

## Özet

- All-in-one imajının giriş betiği SIGTERM'i iletmiyor. `docker stop` 10 saniye sonra her şeyi öldürüyor. Denemelerimizde Collector'ın kabul ettiği kayıtların %7–12'si kayboldu ve MongoDB temiz kapanmadı. `--init` durumu kötüleştirdi.
- `kapanis.sh` sarmalayıcısı bileşenleri sırayla durduruyor: önce Collector, sonra arayüz, en son veritabanları. Kayıp sıfıra indi, kapanış 3–4 saniyeye düştü. `baslat.sh`'ta `GUVENLI_KAPANIS=1` ile etkinleşiyor.
- Collector veriyi 5 saniyeye kadar bellekte topluyor. Başarısız yazmaları da 5 dakika boyunca bellekte bekletip yeniden deniyor. Bu süreyi aşan kesintiler ve yeniden başlatmalar sessiz kayba yol açıyor.
- İmajın sağlık kontrolü yalnızca arayüze bakıyor. ClickHouse donmuşken bile "healthy" dedi. Uçtan uca bir nabız kontrolü gerçek sorunu yakaladı.
- Yedek iki parçalı: ClickHouse (telemetri) ve MongoDB (hesaplar, anahtarlar, dashboard'lar, alarmlar). MongoDB yedeği, `mongo:5.0.32-focal` imajıyla ve `--network container:` seçeneğiyle port açmadan alınabiliyor.
- Boş bir kuruluma geri yüklerken önce ClickHouse, sonra MongoDB yüklenmeli. Collector'ın oluşturduğu boş tablolar yedekteki tanımlarla çakışırsa kaldırılmalı. Bu sırayla hesaplar, anahtarlar, dashboard'lar ve telemetri eksiksiz geri geldi.
- 2.47.0'dan 2.49.0'a yükseltme yedek, düzgün durdurma ve aynı disklerle yeni sürüm sırasıyla sorunsuz geçti. Sürüm düşürmeyi denemedik.

## Kendinizi sınayın

1. `docker stop` ile durdurulan bir all-in-one container'ı 137 koduyla kapanıyor. Bu kod ne anlama geliyor ve hangi verileri tehlikeye atıyor?
2. Bir arkadaşınız sorunu çözmek için container'ı `--init` ile çalıştırmayı önerdi. Neden işe yaramaz? Ne olur?
3. Docker container'ın "healthy" olduğunu söylüyor, ama kullanıcılar arama ekranının boş geldiğinden şikâyet ediyor. Nereden başlarsınız? Bu durumu önceden nasıl fark edebilirdiniz?
4. Yalnızca ClickHouse'u yedekleyen bir ekip sunucusunu kaybetti. Yeni kurulumda neleri geri getirebilir, neleri getiremez?
5. Geri yükleme sırasında `CANNOT_RESTORE_TABLE` hatası aldınız. Bu hata neden çıktı? Neden ClickHouse'u MongoDB'den önce yüklemek gerekiyor?
6. Kendi ortamınız için bir yedekleme planı yazın: hangi depoyu ne sıklıkla yedeklersiniz, yedekleri nerede saklarsınız, geri yüklemeyi ne zaman denersiniz?
