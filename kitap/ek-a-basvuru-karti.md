# Ek A — Port ve Komut Başvuru Kartı

Bu ek, kitap boyunca kullandığımız portları, adresleri, ortam değişkenlerini ve komutları tek yerde topluyor. Ayrıntı için parantez içindeki bölüme bakın. Bütün değerler ClickStack 2.49.0 all-in-one imajıyla denendi.

## Portlar

### All-in-one container'ı

| Port | Ne? | Bizim kurulumda | Bölüm |
|---|---|---|---|
| 8080 | Arayüz. Ayrıca `/api/...` altında arka uca vekil | `127.0.0.1:8080` | 3 |
| 8000 | Arka uç: REST API (`/api/v2`) ve MCP (`/mcp`) | `API_PORTU=8000` ile `127.0.0.1:8000` | 18 |
| 4317 | OTLP/gRPC veri alımı | `127.0.0.1:4317` | 3 |
| 4318 | OTLP/HTTP veri alımı | `127.0.0.1:4318` | 3 |
| 8123 | ClickHouse HTTP arayüzü | `127.0.0.1:8123` | 5 |
| 9000 | ClickHouse yerel protokolü | Dışarı açık değil | 5 |
| 27017 | MongoDB | Dışarı açık değil | 19 |
| 4320 | OpAMP (Collector yapılandırmasını arayüzden alır) | Dışarı açık değil | 3 |
| 13133 | Collector sağlık kontrolü | Dışarı açık değil | 19 |

### Örnek uygulamalar

| Port | Ne? | Bölüm |
|---|---|---|
| 5000 | Kitapçı katalog servisi (Python) | 6, 7 |
| 3000 | Kitapçı web servisi (Node.js); Bölüm 17'de `kubectl port-forward` ile arayüz | 7, 17 |
| 14318 | Ajan Collector'ın OTLP/HTTP portu | 8 |
| 13133 | Ajan Collector'ın sağlık kontrolü | 8 |
| 8088 | Kitapçı'nın Nginx girişi | 9 |
| 9000 | Yerel webhook alıcısı | 13 |
| 8090 | Oturum kaydı örneğinin Nginx girişi | 14 |
| 8443 | Compose kurulumunda HTTPS arayüz | 15 |

## Adresler

| Adres | Ne döner? | Bölüm |
|---|---|---|
| `http://localhost:8080/api/health` | Arayüzün sağlık durumu ve sürümü | 19 |
| `http://localhost:8080/api/installation` | `{"isTeamExisting":true}`: hesap oluşturulmuş mu? | 3 |
| `http://localhost:4318/v1/logs`, `/v1/traces`, `/v1/metrics` | OTLP/HTTP veri alımı. Anahtarsız istek `401` | 3, 4 |
| `http://localhost:8000/api/v2/...` | REST API (arka uç portu) | 18 |
| `http://localhost:8080/api/api/v2/...` | Aynı REST API, arayüz portu üzerinden | 18 |
| `http://localhost:8080/api/mcp` | MCP sunucusu | 18 |
| `http://localhost:8123/ping` | ClickHouse: `Ok.` | 19 |

## Anahtarlar

| Anahtar | Nerede? | Ne için? | Nasıl gönderilir? |
|---|---|---|---|
| Ingestion API key | **Team settings → API keys** | Veri göndermek | `authorization: <anahtar>` başlığı |
| Personal access key | **Team settings → API keys** | REST API, MCP, Terraform (sizin adınıza) | `Authorization: Bearer <anahtar>` |
| Organization API key | **Team settings → API keys → Create API key** | CI ve otomasyon (takım adına, süreli, kapsamlı) | `Authorization: Bearer hdx_...` |

## Ortam değişkenleri

### Bizim betiklerimiz

| Değişken | Ne işe yarar? | Bölüm |
|---|---|---|
| `CLICKSTACK_SURUM` | `baslat.sh`'ın kullanacağı imaj sürümü (varsayılan `2.49.0`) | 3 |
| `WEBHOOK_HOSTNAME_ALLOWLIST` | `baslat.sh`: özel ağdaki webhook hedeflerine izin verir | 13 |
| `API_PORTU` | `baslat.sh`: REST API portunu yayınlar | 18 |
| `GUVENLI_KAPANIS` | `baslat.sh`: `kapanis.sh` sarmalayıcısıyla başlatır | 19 |
| `CLICKSTACK_API_KEY` | Örneklerde veri gönderme (ingestion) anahtarı | 3 |
| `CLICKSTACK_ERISIM_ANAHTARI` | Bölüm 18 ve 19 betiklerinde kişisel erişim anahtarı | 18 |

> **Dikkat:** Terraform sağlayıcısı `CLICKSTACK_API_KEY` adını **kişisel erişim anahtarı** için kullanıyor (Bölüm 18).

### ClickStack'in kendi değişkenleri

| Değişken | Ne işe yarar? | Bölüm |
|---|---|---|
| `WEBHOOK_HOSTNAME_ALLOWLIST` | Webhook'ların gidebileceği özel ağ adları | 13 |
| `HYPERDX_OTEL_EXPORTER_TABLES_TTL` | Tabloların varsayılan saklama süresi (`720h`) | 16 |
| `HYPERDX_OTEL_EXPORTER_LOGS_TTL`, `..._TRACES_TTL`, `..._METRICS_TTL`, `..._SESSIONS_TTL` | Veri türüne göre saklama süresi | 16 |
| `HYPERDX_OTEL_EXPORTER_RECONCILE_TABLE_TTL` | Var olan tabloların saklama süresini de güncelle (`ALTER TTL` yetkisi ister) | 16 |
| `HYPERDX_OTEL_BATCH_TIMEOUT` | Collector'ın toplu yazma süresi (`5s`) | 19 |
| `EXPRESS_SESSION_SECRET` | Oturum çerezlerini imzalayan anahtar | 15 |
| `USAGE_STATS_ENABLED` | Kullanım istatistiği gönderimi | 15 |

## Komutlar

### Kurulum ve yaşam döngüsü

```bash
# Başlat (ornekler/bolum-03-ilk-kurulum)
WEBHOOK_HOSTNAME_ALLOWLIST=webhook-alici API_PORTU=8000 GUVENLI_KAPANIS=1 ./baslat.sh

# Durdur ve yeniden başlat
docker stop clickstack
./baslat.sh

# Container'ı yeniden oluştur (veriler .volumes/ altında kalır)
docker stop clickstack && docker rm clickstack && ./baslat.sh
```

### Teşhis

```bash
docker exec clickstack tail -50 /var/log/otel-collector.log   # Collector
docker exec clickstack tail -50 /var/log/app.log              # arayüz, API, alarmlar
docker exec clickstack clickhouse-client                       # ClickHouse kabuğu
curl -s http://localhost:8080/api/health                       # arayüz ayakta mı?
curl -s -o /dev/null -w '%{http_code}\n' -X POST http://localhost:4318/v1/logs \
  -H 'Content-Type: application/json' -d '{}'                  # 401 bekleniyor
```

### ClickHouse'ta sık kullanılan sorgular

```sql
-- Tablo boyutları (Bölüm 16)
SELECT table, formatReadableSize(sum(bytes_on_disk)) AS disk, sum(rows) AS satir
FROM system.parts WHERE active AND database = 'default' GROUP BY table ORDER BY sum(bytes_on_disk) DESC;

-- Son hatalı sorgular (Bölüm 19)
SELECT event_time, exception_code, substring(exception, 1, 100)
FROM system.query_log
WHERE type IN ('ExceptionWhileProcessing', 'ExceptionBeforeStart') AND event_date = today()
ORDER BY event_time DESC LIMIT 10;

-- Saklama süresi (Bölüm 16)
SELECT name, extract(create_table_query, 'TTL [^S]*') FROM system.tables WHERE database = 'default';
```

### Yedek, sağlık, API (`ornekler/bolum-18-api`, `ornekler/bolum-19-uretim`)

```bash
./yedekle.sh                                   # MongoDB + ClickHouse
./geri-yukle.sh yedekler/<zaman> <container>   # yeni ve boş bir kuruluma
./saglik.sh                                    # uçtan uca sağlık kontrolü
./api.sh GET sources                           # REST API
./mcp.sh tools/list                            # MCP
```

## Arama sözdizimi (Lucene)

| Yazım | Anlamı | Not |
|---|---|---|
| `zaman aşımı` | Gövdede (Logs) ya da span adında (Traces) **tam kelime** arar | Türkçe büyük harfler küçültülmez |
| `ServiceName:odeme` | Alan **içerir**, büyük-küçük harf duyarsız | |
| `ServiceName:"odeme-api"` | Alan **tam eşittir**, duyarlı | |
| `LogAttributes.odeme.yontemi:havale` | Attribute araması (önek gerekli) | `SpanAttributes.`, `ResourceAttributes.` |
| `alan:*` | Alanı olan kayıtlar | |
| `A B`, `A AND B`, `A OR B`, `-A`, `NOT A` | VE, VE, VEYA, DEĞİL | Parantezle gruplanır |
| `Duration:[100000000 TO 500000000]` | Sayısal aralık | `Duration` nanosaniye |
| `alan:>2000` | **Metin** olarak karşılaştırır | Sayılar için aralık ya da SQL kullanın |
