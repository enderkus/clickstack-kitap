# Bölüm 19 — Üretime Hazırlık ve Sorun Giderme

All-in-one kurulumunu düzgün durdurmak, uçtan uca sağlık kontrolü, tam yedek (MongoDB + ClickHouse) ve boş bir kuruluma geri yükleme.

| Dosya | Ne işe yarar? |
|---|---|
| `kapanis.sh` | All-in-one için PID 1 sarmalayıcısı. `docker stop`'ta önce Collector'ı, sonra arayüzü, en son ClickHouse ve MongoDB'yi durdurur. |
| `saglik.sh` | Arayüz, ClickHouse, Collector ve uçtan uca "nabız" log'u kontrolü. Sorun varsa 1 koduyla çıkar. |
| `yedekle.sh` | MongoDB (`mongodump`) ve ClickHouse (`BACKUP`) yedeğini `yedekler/<zaman>/` altına alır. |
| `geri-yukle.sh` | Bir yedeği yeni ve boş bir all-in-one'a yükler (önce ClickHouse, sonra MongoDB). |

`yedekler/` gerçek veriyi, parola özetlerini ve API anahtarlarını içerir; `.gitignore`'dadır. Paylaşmayın.

## Düzgün kapanış

```bash
cd ../bolum-03-ilk-kurulum
docker stop clickstack            # sarmalayıcı yoksa bu adım 10 sn sürer ve SIGKILL ile biter
docker rm clickstack              # veriler .volumes/ altında kalır
WEBHOOK_HOSTNAME_ALLOWLIST=webhook-alici API_PORTU=8000 GUVENLI_KAPANIS=1 ./baslat.sh
docker stop clickstack            # ~3-4 sn, çıkış kodu 0
docker logs clickstack 2>&1 | grep kapanis
```

## Sağlık kontrolü

```bash
export CLICKSTACK_API_KEY=<ingestion-api-key>
export CLICKSTACK_ERISIM_ANAHTARI=<personal-access-key>
CLICKHOUSE_ADRES=http://localhost:8123 ./saglik.sh
```

Başka adresler için: `CLICKSTACK_ADRES`, `OTLP_ADRES`, `BEKLEME_SN`.

## Yedek ve geri yükleme

```bash
./yedekle.sh                       # varsayılan container adı: clickstack

# Prova: yeni ve boş bir all-in-one (arayüzde hesap OLUŞTURMAYIN)
docker run -d --name felaket-deneme \
  -p 127.0.0.1:38080:8080 -p 127.0.0.1:38318:4318 \
  clickhouse/clickstack-all-in-one:2.49.0
until [ "$(docker inspect -f '{{.State.Health.Status}}' felaket-deneme)" = healthy ]; do sleep 2; done
./geri-yukle.sh yedekler/<zaman> felaket-deneme
sleep 30                           # Collector yapılandırmasını takım geri gelince alır
CLICKSTACK_ADRES=http://localhost:38080 OTLP_ADRES=http://localhost:38318 ./saglik.sh
docker rm -fv felaket-deneme       # -v: isimsiz ClickHouse volume'ünü de siler
```

Gerekenler: Docker, `curl`, `jq`; yedek için `mongo:5.0.32-focal` imajı (ilk çalıştırmada indirilir).
