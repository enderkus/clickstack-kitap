# Bölüm 17 — Kubernetes'e Helm ile Kurulum

Bölüm 15'te ClickStack'i tek bir sunucuda Docker Compose ile kurduk. Birçok ekip uygulamalarını ise Kubernetes üzerinde çalıştırıyor. Kubernetes, container'ları bir sunucu grubuna yerleştiren, çökeni yeniden başlatan, diskleri ve ağı yöneten bir platform. Böyle bir ortamda ClickStack'i de aynı platforma kurmak doğal bir seçim. ClickStack belgeleri, resmî Helm şablonunu üretim için önerilen yöntem olarak gösteriyor.

Bu bölümde kendi bilgisayarımızda küçük bir Kubernetes kümesi kurup ClickStack'i Helm ile içine yerleştireceğiz. Varsayılan kurulumun güvenlik açısından nerelerde eksik kaldığını ölçeceğiz ve bunları tek tek kapatacağız. En sonda da verileri kaybetmeden kaldırıp yeniden kurmayı deneyeceğiz. Bu, belgelerde yazmayan bir tuzağı ortaya çıkaracak.

Bu bölüm Kubernetes'in temellerini bildiğinizi varsayıyor: pod, Deployment, Service, Secret ve `kubectl` komutu size yabancı olmamalı.

**Bu bölümde:**

- kind ile yerel bir Kubernetes kümesi kurmayı,
- ClickStack'i iki aşamalı Helm kurulumuyla yerleştirmeyi,
- Varsayılan parolaları ve parolasız ClickHouse kullanıcısını kapatmayı,
- Küme içinden veri göndermeyi,
- NetworkPolicy ile veritabanlarına erişimi kısıtlamayı,
- Verileri koruyarak kaldırıp yeniden kurmayı öğreneceksiniz.

**Örnek klasörü:** `ornekler/bolum-17-helm/`

## 17.1 Araçlar ve yerel küme

Üç araca ihtiyacımız var:

| Araç | Ne işe yarar? | Sürüm |
|---|---|---|
| **kind** | Docker container'ları içinde bir Kubernetes kümesi çalıştırır. Adı "Kubernetes in Docker"dan geliyor | 0.33.0 |
| **kubectl** | Kubernetes'in komut satırı aracı | 1.38.0 |
| **Helm** | Kubernetes'in paket yöneticisi. Bir uygulamanın bütün Kubernetes kaynaklarını tek bir şablondan (chart) kurar | 4.3.3 |

Üçünü de projelerin GitHub sayfalarından ve resmî indirme adreslerinden, sağlama toplamlarını (checksum) doğrulayarak indirdik. Kurulum adımları işletim sistemine göre değiştiği için burada tekrarlamıyoruz. Gerçek bir kümeniz varsa kind adımını atlayabilirsiniz.

Örnek klasöründeki `kind.yaml` tek düğümlü bir küme tanımlıyor:

```yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
name: clickstack
nodes:
  - role: control-plane
```

```bash
cd ornekler/bolum-17-helm
kind create cluster --config kind.yaml
kubectl get nodes
```

```text
NAME                       STATUS   ROLES           AGE   VERSION
clickstack-control-plane   Ready    control-plane   22s   v1.37.0
```

Küme bir buçuk dakikada hazır oldu. kind, kümeye bağlanma bilgilerini `~/.kube/config` dosyasına yazar ve `kubectl`'i bu kümeye yönlendirir.

## 17.2 Şablon belgelerden yeni

ClickStack'in Helm şablonunu ekleyip sürümlerine bakalım:

```bash
helm repo add clickstack https://clickhouse.github.io/ClickStack-helm-charts
helm repo update
helm search repo clickstack --versions | head -4
```

```text
NAME                           	CHART VERSION	APP VERSION	DESCRIPTION
clickstack/clickstack          	3.9.1        	2.48.0     	A Helm chart for ClickStack - Full-stack observ...
clickstack/clickstack          	3.9.0        	2.47.0     	A Helm chart for ClickStack - Full-stack observ...
clickstack/clickstack          	3.8.0        	2.46.0     	A Helm chart for ClickStack - Full-stack observ...
```

İki şeye dikkat edin. Birincisi, şablonun en yeni sürümü 3.9.1 ve varsayılan olarak ClickStack 2.48.0'ı kuruyor. Kitap boyunca 2.49.0 kullandığımız için imaj sürümünü kendimiz belirleyeceğiz. İkincisi, ClickStack belgelerinin Helm sayfası **2.x** şablonunu anlatıyor. Şablonun yükseltme notları (`docs/UPGRADE.md`) arada önemli değişiklikler olduğunu söylüyor:

- **3.0.0:** Ingress ayarları değişti. `host`, `tls` gibi alanların yerini Kubernetes'in Ingress tanımını olduğu gibi alan bir `spec` aldı.
- **3.8.0:** Ayarların üst anahtarı `hyperdx`'ten `clickstack`'e taşındı. Eski anahtar bir süre daha çalışıyor, ama kurulum çıktısında bir uyarı basılıyor.

Belgelerdeki örnekleri 3.9.1 ile denedik. Ingress örneği şu hatayla durdu:

```text
Error: execution error at (clickstack/templates/hyperdx/ingress.yaml:4:4): clickstack.ingress.spec is required when ingress is enabled
```

`hyperdx.frontendUrl` ayarını içeren örnek ise kurulumu baştan reddetti:

```text
Error: INSTALLATION FAILED: execution error at (clickstack/templates/hyperdx/configmap.yaml:2:4): these values from chart 1.x or 2.x are no longer read, see docs/UPGRADE.md:
- hyperdx.frontendUrl: use clickstack.config.FRONTEND_URL
```

Bu yüzden bu bölümde belgeleri değil, şablonun kendi varsayılan değerlerini temel aldık. Bunları her zaman şablondan okuyabilirsiniz:

```bash
helm show values clickstack/clickstack --version 3.9.1 > varsayilanlar.yaml
```

> **İpucu:** Helm şablonu kurarken sürümü her zaman `--version` ile sabitleyin. Belirtmezseniz Helm en yenisini kurar. Bir sonraki kurulumda farklı bir şablonla karşılaşabilirsiniz.

## 17.3 İki aşamalı kurulum

Bölüm 15'te ClickHouse ve MongoDB'yi birer container olarak çalıştırmıştık. Helm şablonu ise onları **operatörlerle** kuruyor. Operatör, Kubernetes içinde çalışan ve belirli bir yazılımı nasıl işleteceğini bilen bir program. Siz ona "tek kopyalı bir ClickHouse kümesi istiyorum" dersiniz. Pod'ları, diskleri, kullanıcıları ve ayarları o oluşturur. Bu isteği de Kubernetes'e yeni kaynak türleri (CRD) ekleyerek alır.

Bu yüzden kurulum iki aşamalı. Önce operatörler:

```bash
helm install clickstack-operators clickstack/clickstack-operators --version 1.1.1 --wait
kubectl get pods
```

```text
NAME                                                              READY   STATUS    RESTARTS   AGE
clickstack-operators-clickhouse-operator-controller-manageflf9r   1/1     Running   0          29s
mongodb-kubernetes-operator-7cc594d4b4-bxx9m                      1/1     Running   0          29s
```

30 saniyede iki operatör çalışmaya başladı: ClickHouse Operator ve MongoDB Kubernetes Operator. Kubernetes'e `ClickHouseCluster`, `KeeperCluster` ve `MongoDBCommunity` gibi yeni kaynak türleri eklendi.

> **Not:** Belgeler operatörlerin hazır olduğunu `kubectl get pods -l app.kubernetes.io/instance=clickstack-operators` ile kontrol etmeyi öneriyor. Bu komut yalnızca ClickHouse operatörünü gösteriyor, çünkü MongoDB operatörünün pod'unda bu etiket yok. Yukarıdaki gibi `--wait` kullanmak daha güvenilir.

## 17.4 Varsayılan değerlerde neler var?

İkinci aşamaya geçmeden önce varsayılan değerlere bakalım. Üç şey dikkatimizi çekti.

**Parolalar herkesçe biliniyor.** Şablon bütün parolaları değerler dosyasında açıkça veriyor:

```yaml
clickstack:
  secrets:
    HYPERDX_API_KEY: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
    CLICKHOUSE_PASSWORD: "otelcollectorpass"
    CLICKHOUSE_APP_PASSWORD: "hyperdx"
    MONGODB_PASSWORD: "hyperdx"
```

Bunları değiştirmeden kurulan her ClickStack, aynı parolalarla çalışır.

**Kullanım istatistiği açık.** `clickstack.config.USAGE_STATS_ENABLED` varsayılan olarak `"true"`. Bölüm 15'te olduğu gibi kapatacağız.

**Collector'ın ClickHouse yetkileri eksik.** Şablon, Collector kullanıcısına `GRANT SELECT,INSERT,CREATE,SHOW ON default.*` veriyor. Bölüm 15'te bu listede `ALTER SETTINGS` olmadığında Collector'ın her açılışta uyarı verdiğini görmüştük. Aynı uyarıyı Kubernetes kurulumunda da gördük.

Parolalar için örnek klasöründeki `hazirla.sh` betiğini yazdık. Betik, Bölüm 15'teki gibi rastgele parolalar üretip `gizli-degerler.yaml` dosyasına yazıyor (izinleri 600):

```bash
./hazirla.sh
```

```text
gizli-degerler.yaml oluşturuldu.
secret/clickhouse-yonetici created
Parola clickhouse-yonetici-parolasi.txt dosyasında.
```

Betiğin ikinci yarısının neden gerektiğini 17.6'da göreceğiz. Kendi ayarlarımızı da `degerler.yaml` dosyasına yazdık:

```yaml
clickstack:
  deployment:
    image:
      tag: "2.49.0"            # şablonun varsayılanı 2.48.0; kitap boyunca 2.49.0 kullandık
  config:
    USAGE_STATS_ENABLED: "false"            # kullanım istatistiği gönderme (varsayılan: true)
    HYPERDX_OTEL_EXPORTER_LOGS_TTL: "336h"  # log'lar 14 gün (Bölüm 16)
    HYPERDX_OTEL_EXPORTER_TRACES_TTL: "168h"

otel-collector:
  image:
    tag: "2.49.0"
```

Dosyanın devamında ClickHouse ile ilgili iki ayar daha var. Onları da 17.6'da açıklayacağız. Bölüm 16'daki saklama süresi değişkenlerini de burada kullandık. Helm şablonunda bunlar `clickstack.config` altında doğrudan Collector'a iletiliyor.

> **Not:** Şablon arayüzü `docker.hyperdx.io/hyperdx/hyperdx` imajından kuruyor. Bu kayıt defterindeki `2.49.0` etiketiyle Docker Hub'daki `clickhouse/clickstack:2.49.0` aynı imaj, özetleri (digest) birebir aynı.

## 17.5 ClickStack'i kurmak

```bash
helm install clickstack clickstack/clickstack --version 3.9.1 \
  -f degerler.yaml -f gizli-degerler.yaml --wait --timeout 15m
kubectl get pods
```

```text
NAME                                                              READY   STATUS      RESTARTS        AGE
clickstack-app-5b6ccfb9f9-nxtgn                                   1/1     Running     0               6m13s
clickstack-clickhouse-clickhouse-0-0-0                            1/1     Running     3 (4m12s ago)   4m45s
clickstack-clickhouse-clickhouse-version-probe-3d39d859-n47h4     0/1     Completed   0               6m13s
clickstack-keeper-keeper-0-0                                      1/1     Running     0               6m13s
clickstack-mongodb-0                                              2/2     Running     0               6m13s
clickstack-operators-clickhouse-operator-controller-manageflf9r   1/1     Running     0               6m58s
clickstack-otel-collector-c5cf794bc-c22db                         1/1     Running     6 (2m43s ago)   6m13s
mongodb-kubernetes-operator-7cc594d4b4-bxx9m                      1/1     Running     0               6m58s
```

İlk kurulum 6 dakika 13 saniye sürdü. Sürenin çoğu imajların indirilmesiydi. İmajlar önbellekteyken yaptığımız sonraki kurulumlar 41-51 saniyede bitti.

`RESTARTS` sütununa dikkat edin: ClickHouse 3, Collector 6 kez yeniden başlamış. Kaygılanmayın. Bölüm 15'teki Compose dosyasında `depends_on` ile bileşenlerin başlama sırasını belirlemiştik. Kubernetes'te böyle bir sıra yok. Her bileşen aynı anda başlıyor ve bağımlı olduğu bileşen hazır değilse çöküp yeniden deneniyor. Günlüklerde bunun izleri açıkça görünüyor. ClickHouse, Keeper hazır olmadan bağlanmaya çalışmış ve `Coordination::Exception` hatası almış. Collector ise arayüzün OpAMP portuna (`4320`) bağlanamamış (`connection refused`). Hepsi birkaç dakika içinde kendiliğinden düzeldi.

Kurulan bileşenler Bölüm 15'tekilerle aynı, birinin dışında: **Keeper**. Keeper, ClickHouse kopyalarının birbiriyle uyum içinde çalışmasını sağlayan koordinasyon servisi. Tek kopyalı bir kurulumda bile operatör, veritabanını Keeper'a bağlı olarak oluşturuyor. Bunun önemini 17.9'da göreceğiz.

Operatörlerin yönettiği kaynaklara da bakalım:

```bash
kubectl get clickhousecluster,keepercluster,mongodbcommunity
kubectl get pvc
```

```text
NAME                                                     READY   STATUS                 READYREPLICAS   REPLICAS   VERSION
clickhousecluster.clickhouse.com/clickstack-clickhouse   True    All shards are ready   1               1          26.8.64.6

NAME                                             READY   STATUS                       READYREPLICAS   REPLICAS   VERSION
keepercluster.clickhouse.com/clickstack-keeper   True    Standalone Keeper is ready   1               1          26.8.64.6

NAME                                                               PHASE     VERSION
mongodbcommunity.mongodbcommunity.mongodb.com/clickstack-mongodb   Running   5.0.32

NAME                                                               STATUS   CAPACITY   ...
clickhouse-storage-volume-clickstack-clickhouse-clickhouse-0-0-0   Bound    10Gi
clickhouse-storage-volume-clickstack-keeper-keeper-0-0             Bound    5Gi
data-volume-clickstack-mongodb-0                                   Bound    10G
logs-volume-clickstack-mongodb-0                                   Bound    2G
```

Şablon ClickHouse 26.8.64.6 ve MongoDB 5.0.32 kuruyor. Her bileşen kendi kalıcı diskini (PersistentVolumeClaim, PVC) almış. ClickHouse için 10 GiB varsayılan. Bölüm 16'daki kapasite hesabını yaptıktan sonra bunu `clickhouse.cluster.spec.dataVolumeClaimSpec` ile kendi ihtiyacınıza göre ayarlayın.

## 17.6 Parolasız yönetici

Kurulumdan sonra ClickHouse'un kullanıcılarına baktık:

```bash
kubectl exec clickstack-clickhouse-clickhouse-0-0-0 -c clickhouse-server -- \
  clickhouse-client --query "SELECT name, auth_type, host_ip FROM system.users FORMAT PrettyCompact"
```

```text
   ┌─name──────────┬─auth_type──────────────┬─host_ip──┐
1. │ default       │ ['no_password']        │ ['::/0'] │
2. │ otelcollector │ ['plaintext_password'] │ ['::/0'] │
3. │ app           │ ['plaintext_password'] │ ['::/0'] │
4. │ operator      │ ['sha256_password']    │ ['::/0'] │
   └───────────────┴────────────────────────┴──────────┘
```

`default` kullanıcısının parolası yok ve her adresten (`::/0`) bağlanabiliyor. Yetkileri de şöyle:

```text
GRANT ALL ON *.* TO default WITH GRANT OPTION
```

Bölüm 15'te resmî Compose dosyasındaki parolasız `default` kullanıcısını, parolalı bir yönetici kullanıcısıyla değiştirmiştik. Helm kurulumunda bu kullanıcıya kimler ulaşabiliyor? Kümede çalışan sıradan bir pod'dan denedik:

```bash
kubectl run curl-deneme --rm -i --restart=Never --image=curlimages/curl:8.24.0 -- \
  curl -s 'http://clickstack-clickhouse-clickhouse-headless:8123/?query=SELECT+currentUser(),count()+FROM+default.otel_logs'
```

```text
default	1
```

Parola sormadan bağlandık ve log tablosunu okuduk. Aynı yolla bir tablo oluşturup silmeyi de denedik, ikisi de başarılı oldu. Yani kümede çalışan **herhangi bir pod**, ClickStack'in bütün verisini okuyabilir, değiştirebilir ve silebilir. Şablonun güvenlik notları (`docs/SECURITY-HARDENING.md`) ClickHouse'un kümedeki her pod'dan erişilebilir olduğunu söylüyor, ama `default` kullanıcısının parolasız ve tam yetkili olduğundan söz etmiyor.

ClickHouse operatörü bunun için bir ayar sunuyor: `ClickHouseCluster` kaynağındaki `settings.defaultUserPassword` alanı (`kubectl explain clickhousecluster.spec.settings.defaultUserPassword` ile görebilirsiniz). `hazirla.sh` rastgele bir parola üretip SHA-256 özetini `clickhouse-yonetici` adlı bir Secret'a koyuyor. `degerler.yaml` de operatöre bu Secret'ı gösteriyor:

```yaml
clickhouse:
  cluster:
    spec:
      settings:
        defaultUserPassword:
          passwordType: password_sha256_hex
          secret:
            name: clickhouse-yonetici
            key: parola-sha256
```

Ayarı `helm upgrade` ile uyguladıktan sonra aynı denemeyi tekrarladık:

```text
parolasız: Code: 194. DB::Exception: default: Authentication failed: password is incorrect, or there is no user with such name
parolayla: default
```

Artık `default` kullanıcısı yalnızca parolayla bağlanıyor. Parolanın kendisi `clickhouse-yonetici-parolasi.txt` dosyasında, yalnızca sizde.

### Düz metin parolalar

Kullanıcı listesindeki `plaintext_password` da dikkatimizi çekti. Collector ve arayüz kullanıcılarının parolaları nerede saklanıyor? Kümedeki bütün ConfigMap ve Secret'larda Collector parolasını aradık:

```text
düz: configmap/clickstack-clickhouse-clickhouse-0-0
secret içinde: secret/clickstack-secret
```

Parola beklenen yerde, `clickstack-secret` adlı Secret'ta duruyor. Ama operatörün ClickHouse ayarlarından ürettiği bir **ConfigMap**'te de düz metin olarak görünüyor. ConfigMap'ler gizli bilgi için tasarlanmamıştır. Kubernetes'te ConfigMap okuma yetkisi genellikle Secret okuma yetkisinden çok daha geniş dağıtılır.

ClickHouse, parolanın kendisi yerine SHA-256 özetini de kabul ediyor. `hazirla.sh` bu yüzden `gizli-degerler.yaml` dosyasına şu bölümü de ekliyor:

```yaml
clickhouse:
  cluster:
    spec:
      settings:
        extraUsersConfig:
          users:
            otelcollector:
              password: null
              password_sha256_hex: "<parolanın SHA-256 özeti>"
            app:
              password: null
              password_sha256_hex: "<parolanın SHA-256 özeti>"
```

`password: null`, Helm'de bir değeri silmenin yoludur. Şablonun koyduğu düz parolayı kaldırıp yerine özeti koyuyoruz. Collector ve arayüz, ClickHouse'a bağlanırken parolanın kendisini `clickstack-secret`'tan okumaya devam ediyor. ClickHouse ise gelen parolayı özetle karşılaştırıyor. Yükseltmeden sonra:

```text
default	['sha256_password']
otelcollector	['sha256_password']
app	['sha256_password']
operator	['sha256_password']
```

ConfigMap'te düz parola kalmadı, Collector yazmaya ve arayüz sorgulamaya devam etti.

### Collector'ın eksik yetkisi

Son olarak 17.4'te sözünü ettiğimiz `ALTER SETTINGS` yetkisini ekledik:

```yaml
        extraUsersConfig:
          users:
            otelcollector:
              grants:
                - query: "GRANT SELECT, INSERT, CREATE, SHOW, ALTER SETTINGS ON default.*"
```

Yetkiler bir liste olduğu için Helm şablonun listesiyle birleştirmiyor, onun yerine bizimkini koyuyor. Bu yüzden bütün yetkileri yazdık. Burada küçük bir zamanlama sorunuyla karşılaştık. `helm upgrade` her seferinde Collector'ı yeniden başlatıyor. Collector, ClickHouse yeni yetkiyi yüklemeden açıldı ve uyarıyı bir kez daha verdi:

```text
[seed] WARNING: could not set the text index block size on otel_logs: code: 497, message: otelcollector: Not enough privileges. ...
```

Collector'ı bir kez daha yeniden başlatınca uyarı kayboldu:

```bash
kubectl rollout restart deploy/clickstack-otel-collector
```

## 17.7 Arayüz ve ilk veri

Şablon bütün servisleri `ClusterIP` türünde, yani yalnızca küme içinden erişilebilir kuruyor. Arayüze bilgisayarımızdan ulaşmak için port yönlendirme kullanıyoruz:

```bash
kubectl port-forward svc/clickstack-app 3000:3000
```

Şablonun varsayılan `FRONTEND_URL` değeri `http://localhost:3000` olduğu için bu portu seçtik. Tarayıcıda `http://localhost:3000` adresini açıp Bölüm 3'teki gibi hesabımızı oluşturduk. Kaynaklar (Logs, Traces, Metrics, Sessions) kendiliğinden tanımlanmıştı. Bunlara ek olarak bir de **PromQL** kaynağı vardı. Şablon 3.7.0'dan beri ClickHouse'un Prometheus uyumlu sorgu desteğini varsayılan olarak açıyor.

![Helm ile kurulan ClickStack'in bağlantı ayarı](gorseller/bolum-17/02-baglanti.png)

Bağlantı, ClickHouse'a operatörün oluşturduğu `clickstack-clickhouse-clickhouse-headless` servisi üzerinden ve `app` kullanıcısıyla gidiyor.

> **Dikkat:** Port yönlendirme yalnızca deneme ve tek seferlik yönetim işleri içindir. Gerçek bir kurulumda arayüzü TLS'li bir Ingress arkasında yayınlayın. Şablonun güvenlik notları, arayüzü internete OAuth/OIDC gibi bir kimlik doğrulama katmanı olmadan açmamayı öneriyor.

### Küme içinden veri göndermek

Kubernetes'teki uygulamalarınız Collector'a küme içinden, `clickstack-otel-collector` servisi üzerinden ulaşır. Bunu `veri-gonder.yaml` adlı küçük bir Job ile denedik. Job, `curl` ile Bölüm 3'teki gibi bir OTLP log kaydı gönderiyor. API anahtarını bir Secret'tan okuyor:

```bash
kubectl create secret generic kitap-api-anahtari --from-literal=anahtar='<API anahtarınız>'
kubectl apply -f veri-gonder.yaml
kubectl logs job/veri-gonder
```

İlk denememiz hesabı oluşturduktan hemen sonraydı ve başarısız oldu:

```text
curl: (7) Failed to connect to clickstack-otel-collector:4318 after 0 ms: Could not connect to server
```

Bölüm 15'te gördüğümüz davranışın aynısı. Collector, bir hesap ve API anahtarı oluşana kadar OTLP portlarını açmıyor. Anahtarı arayüzden OpAMP ile alıyor ve günlüklerine bakılırsa sunucuyla 30 saniyede bir konuşuyor. Yarım dakika kadar sonra yeniden denedik:

```text
OTLP yanıtı: 200
```

![Küme içinden gönderilen log arayüzde](gorseller/bolum-17/01-kumeden-gelen-log.png)

Belgeler, Helm kurulumundan sonra API anahtarını arayüzden alıp `HYPERDX_API_KEY` değeri olarak şablona vermeyi ve pod'ları yeniden başlatmayı anlatıyor. Biz bu adımı yapmadan veri gönderebildik. Collector anahtarı zaten arayüzden alıyor. Şablonun varsayılan yer tutucu anahtarıyla (`xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`) gönderim yapmayı da denedik. Yanlış ya da boş anahtarla yapılan gönderimler gibi o da `401` ile reddedildi.

## 17.8 Ağ politikası

Parolalar, birinin ClickHouse'a girmesini zorlaştırır. Ağ politikası ise ona hiç ulaşamamasını sağlar. Kubernetes'te varsayılan olarak her pod her pod'a bağlanabilir. **NetworkPolicy** kaynağıyla bunu kısıtlayabilirsiniz. `ag-politikasi.yaml`, ClickHouse'a yalnızca arayüzün, Collector'ın ve ClickHouse operatörünün bağlanmasına izin veriyor. MongoDB için de aynısını yapıyor:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: clickhouse-erisimi
spec:
  podSelector:
    matchLabels:
      app.kubernetes.io/name: clickhouse-server
  policyTypes: [Ingress]
  ingress:
    - from:
        - podSelector:
            matchExpressions:
              - key: app.kubernetes.io/name
                operator: In
                values: [clickstack, otel-collector, clickhouse-operator, clickhouse-server]
```

```bash
kubectl apply -f ag-politikasi.yaml
```

Sonra izin listesinde olmayan bir pod'dan denedik:

```text
ClickHouse: erişilemedi (curl çıkış kodu 28)
Collector: 200
```

ClickHouse'a giden bağlantı zaman aşımına uğradı (`28`). Collector'a gönderim ise serbest, çünkü uygulamalarınızın ona ulaşması gerekiyor. MongoDB'de bağlantının kurulup kurulmadığını ölçtük. Politika varken TCP bağlantısı hiç kurulmadı (`time_connect=0`), politikayı kaldırınca kuruldu. Politikalar uygulanmışken Collector'ın yazmaya, arayüzün sorgulamaya ve oturum açmaya devam ettiğini de doğruladık.

> **Dikkat:** NetworkPolicy'yi uygulayan Kubernetes değil, kümenin ağ eklentisidir (CNI). Eklentiniz desteklemiyorsa politika hata vermeden kabul edilir ve hiçbir şeyi engellemez. Kendi kümenizde de yukarıdaki gibi izin verilmeyen bir pod'dan deneyerek doğrulayın. Bizim kullandığımız kind sürümünün ağ eklentisi (kindnetd) politikaları uyguluyor.

Politikaları Helm'den ayrı, `kubectl apply` ile uyguladık. Bu yüzden `helm uninstall` onları silmiyor. Şablonun `additionalManifests` ayarıyla bunları şablonun bir parçası olarak da kurabilirsiniz.

## 17.9 Kaldırıp yeniden kurmak: bir tuzak

Helm, her kurulum ve yükseltmeyi bir **revizyon** olarak saklar:

```bash
helm history clickstack
```

```text
REVISION	UPDATED                 	STATUS    	CHART           	APP VERSION	DESCRIPTION
1       	Mon Dec 21 07:33:33 2026	superseded	clickstack-3.9.1	2.48.0     	Install complete
2       	Mon Dec 21 07:40:17 2026	superseded	clickstack-3.9.1	2.48.0     	Upgrade complete
3       	Mon Dec 21 07:42:30 2026	superseded	clickstack-3.9.1	2.48.0     	Upgrade complete
4       	Mon Dec 21 07:44:14 2026	deployed  	clickstack-3.9.1	2.48.0     	Upgrade complete
```

`APP VERSION` sütunu 2.48.0 diyor, ama biz 2.49.0 çalıştırıyoruz. Bu sütun çalışan imajı değil, şablonun varsayılanını gösteriyor. Çalışan sürümü pod'ların imajından kontrol edin.

Belgeler, `helm uninstall`'ın kalıcı diskleri (PVC) bilerek silmediğini, böylece yanlışlıkla veri kaybının önlendiğini söylüyor. Biz de "diskler kalıyorsa kaldırıp yeniden kurduğumuzda verimiz geri gelir" diye düşündük ve denedik:

```bash
helm uninstall clickstack
helm install clickstack clickstack/clickstack --version 3.9.1 -f degerler.yaml -f gizli-degerler.yaml --wait --timeout 15m
```

Diskler gerçekten kalmıştı, ama kurulum 10 dakika sonra hâlâ bitmemişti:

```text
NAME                                     READY   STATUS             RESTARTS        AGE
clickstack-clickhouse-clickhouse-0-0-0   0/1     CrashLoopBackOff   6 (3m48s ago)   10m
clickstack-otel-collector-c5cf794bc-...  0/1     CrashLoopBackOff   6 (4m32s ago)   10m
```

ClickHouse'un günlüğü sebebi gösteriyordu:

```text
<Error> Application: Code: 999. Coordination::Exception: Coordination error: Not authenticated, ... (KEEPER_EXCEPTION)
```

ClickHouse, Keeper'a kimlik doğrulayamıyordu. Operatör, ClickHouse'un Keeper'a bağlanırken kullandığı kimliği (`keeper-identity`) ve bazı iç parolaları `clickstack-clickhouse-clickhouse` adlı bir Secret'ta tutuyor. Bu Secret'ın sahibi `ClickHouseCluster` kaynağı. `helm uninstall` kaynağı silince Kubernetes Secret'ı da onunla birlikte sildi. Yeni kurulumda operatör yeni bir kimlik üretti. Diskteki Keeper verisi ise eskisini bekliyordu. Veritabanı da Keeper'a bağlı olduğu için (diskteki tanımı `ENGINE = Replicated(...)`) ClickHouse açılamadı.

Çözüm, kaldırmadan önce bu Secret'ı yedeklemek. `operator-secret-yedekle.sh` bunu yapıyor. Secret'ı, onu kaynağa bağlayan sahiplik bilgisinden (`ownerReferences`) arındırıp bir dosyaya yazıyor:

```bash
./operator-secret-yedekle.sh
```

```text
operator-secret-clickstack-clickhouse-clickhouse.json yazıldı. Geri yüklemek için: kubectl apply -f operator-secret-clickstack-clickhouse-clickhouse.json
```

Denemeyi temiz bir kurulumla baştan yaptık. Hesap oluşturduk, veri gönderdik, Secret'ı yedekledik ve kaldırdık. Ardından yeniden kurmadan önce Secret'ı geri yükledik:

```bash
helm uninstall clickstack
kubectl apply -f operator-secret-clickstack-clickhouse-clickhouse.json
helm install clickstack clickstack/clickstack --version 3.9.1 -f degerler.yaml -f gizli-degerler.yaml --wait --timeout 15m
```

Kurulum 41 saniyede tamamlandı. Operatör, hazır bulduğu Secret'ı sahiplendi ve aynı Keeper kimliğini kullandı. Sonra kontrol ettik:

- ClickHouse'taki log kaydı yerindeydi.
- Eski hesabımızla oturum açabildik. Kullanıcılar MongoDB'nin diskinde duruyordu.
- API anahtarı aynıydı. Collector ile veri göndermeye devam edebildik.

> **Dikkat:** `helm uninstall` yapmadan önce, verileri tutacaksanız `clickstack-clickhouse-clickhouse` Secret'ını mutlaka yedekleyin. Release adınız farklıysa Secret'ın adı da `<release>-clickhouse-clickhouse` olur. Daha iyisi, sürüm değiştirmek ya da ayar güncellemek için hiç kaldırmayın, `helm upgrade` kullanın. Bölüm 16'daki `BACKUP` ile veri yedeği almayı da unutmayın. Disk, yedek değildir.

## 17.10 Üretim için notlar

Yerel bir kind kümesinde çalıştık. Gerçek bir kümede ek olarak şunları düşünün:

- **Disk:** Bulut sağlayıcınızın kalıcı disk türünü (`storageClassName`) ve kapasiteyi Bölüm 16'daki hesaba göre seçin.
- **Kaynak sınırları:** Şablon ClickHouse'a 2 GiB bellek ayırıyor ve sınırlıyor. Kurulumumuzda arayüz ve Collector pod'larında hiçbir kaynak sınırı yoktu. Şablonun güvenlik notları, bellek tüketen saldırılara karşı sınır koymayı öneriyor.
- **ClickHouse'u ayrı işletmek:** Belgeler üretimde ClickHouse'u ve Collector'ı şablondan ayrı yönetmeyi öneriyor. Şablon bunun için `clickhouse.enabled: false` ve `otel-collector.enabled: false` ayarlarını sunuyor. Bağlantıları `clickstack.config` altında kendi servislerinize yönlendirirsiniz.
- **Erişim:** Arayüzü TLS'li bir Ingress ve kimlik doğrulama katmanıyla yayınlayın. OTLP gRPC portunu (4317) internete açmayın. Bu, şablonun güvenlik notlarındaki önerilerden biri.
- **Sürüm takibi:** Şablonu ve ClickStack imajlarını sabit sürümlerle kurun, yükseltmeden önce `docs/UPGRADE.md` dosyasını okuyun.

## Temizlik

Bütün kümeyi silmek, içindeki her şeyi (diskler dahil) siler:

```bash
kind delete cluster --name clickstack
```

## Özet

- Helm şablonu iki aşamada kurulur: önce operatörler (`clickstack-operators`), sonra ClickStack (`clickstack`). ClickHouse, Keeper ve MongoDB'yi operatörler yönetir.
- Şablonun güncel sürümü (3.9.1) belgelerin anlattığı 2.x'ten farklı. Belgelerdeki `hyperdx.frontendUrl` ve Ingress örnekleri bu sürümde hata veriyor. Varsayılanları `helm show values` ile şablondan okuyun ve sürümü `--version` ile sabitleyin.
- Varsayılan parolalar herkesçe biliniyor ve kullanım istatistiği açık. İkisini de kurulumda değiştirin.
- ClickHouse'un `default` kullanıcısı varsayılan olarak parolasız ve tam yetkili, kümedeki her pod'dan erişilebiliyor. `settings.defaultUserPassword` ile kapatın. Diğer kullanıcıların düz parolalarını ConfigMap'ten kaldırmak için `password_sha256_hex` kullanın.
- Collector'ın yetkilerine `ALTER SETTINGS`'i ekleyin. Bölüm 15'teki uyarı burada da çıkıyor.
- Collector, API anahtarını arayüzden OpAMP ile alıyor. `HYPERDX_API_KEY` değerini elle vermeden veri gönderebildik. OTLP portları hesap oluştuktan yarım dakika kadar sonra açıldı.
- NetworkPolicy ile ClickHouse ve MongoDB'ye erişimi ClickStack bileşenleriyle sınırlayın ve politikanın gerçekten uygulandığını deneyerek doğrulayın.
- `helm uninstall` diskleri bırakır ama operatörün Keeper kimliğini taşıyan Secret'ı siler. Bu Secret yedeklenmeden yapılan yeniden kurulumda ClickHouse açılmaz.

## Kendinizi sınayın

1. Helm şablonu neden iki ayrı aşamada kuruluyor? Birinci aşama Kubernetes'e ne ekliyor?
2. İlk kurulumda ClickHouse ve Collector pod'ları birkaç kez yeniden başladı. Bu bir sorun mu? Neden oldu?
3. Kümenizde çalışan sıradan bir pod, varsayılan ayarlarla kurulmuş bir ClickStack'in ClickHouse'una ne yapabilir? Bunu iki farklı katmanda nasıl engellersiniz?
4. NetworkPolicy uyguladınız ve `kubectl apply` hata vermedi. Politikanın çalıştığından neden hâlâ emin olamazsınız? Nasıl doğrularsınız?
5. Bir ekip arkadaşınız ClickStack'i "temiz bir başlangıç" için `helm uninstall` ile kaldırıp yeniden kurdu. Diskler duruyor, ama ClickHouse `CrashLoopBackOff` durumunda. Ne oldu? Önceden ne yapması gerekirdi?
