# Bölüm 13 — Alarmlar

| Dosya | Ne işe yarar? |
|---|---|
| `docker-compose.yml` | ClickStack'in alarm bildirimlerini yakalayan yerel webhook alıcısını (`webhook-alici`) başlatır. |
| `webhook-alici/alici.py` | Gelen her POST isteğinin gövdesini ekrana yazan, yalnızca Python standart kütüphanesini kullanan alıcı. |
| `ariza-simule.sh` | Ödeme servisinde canlı bir arıza taklit eder: belirtilen süre boyunca saniyede bir hata log'u gönderir. |

## Kullanım

```bash
# 1) ClickStack'i, webhook alıcısına izin verecek şekilde yeniden oluşturun (veriler .volumes/ altında kalır)
docker rm -f clickstack
(cd ../bolum-03-ilk-kurulum && WEBHOOK_HOSTNAME_ALLOWLIST=webhook-alici ./baslat.sh)

# 2) Webhook alıcısını başlatın ve gelenleri izleyin
docker compose up -d
docker compose logs -f webhook-alici

# 3) Başka bir terminalde arızayı başlatın (3 dakika)
export CLICKSTACK_API_KEY=...
./ariza-simule.sh 180
```

Webhook adresi (ClickStack arayüzünde): `http://webhook-alici:9000/clickstack`

## Test edilen sürümler

ClickStack 2.49.0. Bulgular:

- Özel ağdaki adresler (Docker servis adları, 10.x, 192.168.x, localhost) SSRF koruması nedeniyle varsayılan olarak engellenir: "Webhook URL resolves to a private or reserved address." İzin vermek için `WEBHOOK_HOSTNAME_ALLOWLIST`.
- Alarm, dakikalık pencereyi pencere bittiği anda değerlendirir. Son birkaç saniyenin henüz yazılmamış verisi sayılmaz (59 satırlık pencerede alarm 57 saydı).
