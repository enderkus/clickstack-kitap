#!/usr/bin/env bash
# Bölüm 3 — ClickStack all-in-one imajını başlatır ve hazır olmasını bekler.
# Veriler bu klasördeki .volumes/ dizininde saklanır; container silinse bile kaybolmaz.
# İsteğe bağlı: WEBHOOK_HOSTNAME_ALLOWLIST=ad1,ad2 ./baslat.sh  (Bölüm 13: özel ağdaki webhook alıcılarına izin verir)
#              API_PORTU=8000 ./baslat.sh                   (Bölüm 18: REST API'yi bu porttan yayınlar)
#              GUVENLI_KAPANIS=1 ./baslat.sh                (Bölüm 19: docker stop'ta bileşenleri sırayla, veri kaybetmeden durdurur)
set -euo pipefail
cd "$(dirname "$0")"

SURUM="${CLICKSTACK_SURUM:-2.49.0}"   # Kitap bu sürümle test edildi.

if docker ps -a --format '{{.Names}}' | grep -qx clickstack; then
  # Aynı adla bir container zaten var: yeniden oluşturmak yerine onu kullan.
  if [ -n "${WEBHOOK_HOSTNAME_ALLOWLIST:-}${API_PORTU:-}${GUVENLI_KAPANIS:-}" ]; then
    echo "Uyarı: WEBHOOK_HOSTNAME_ALLOWLIST, API_PORTU ve GUVENLI_KAPANIS yalnızca yeni oluşturulan container'a uygulanır." >&2
    echo "Önce 'docker stop clickstack && docker rm clickstack' ile container'ı silin (veriler .volumes/ altında kalır)." >&2
  fi
  if [ "$(docker inspect -f '{{.State.Running}}' clickstack)" = "true" ]; then
    echo "ClickStack zaten çalışıyor."
  else
    docker start clickstack >/dev/null
    echo "Durdurulmuş 'clickstack' container'ı yeniden başlatıldı."
  fi
else
  mkdir -p .volumes/db .volumes/ch_data .volumes/ch_logs

  # Sonraki bölümlerdeki örnek uygulamalar ClickStack'e bu ağ üzerinden ulaşır.
  docker network inspect clickstack-ag >/dev/null 2>&1 || docker network create clickstack-ag >/dev/null
  # Bölüm 19: imajın giriş betiği SIGTERM'i iletmez; kapanis.sh bileşenleri sırayla durdurur.
  EK=(); KOMUT=()
  if [ -n "${GUVENLI_KAPANIS:-}" ]; then
    EK=(--stop-timeout 90 -v "$(cd ../bolum-19-uretim && pwd)/kapanis.sh:/etc/local/kapanis.sh:ro" --entrypoint sh)
    KOMUT=(/etc/local/kapanis.sh)
  fi

  docker run -d \
    --name clickstack \
    --network clickstack-ag \
    -p 127.0.0.1:8080:8080 \
    -p 127.0.0.1:4317:4317 \
    -p 127.0.0.1:4318:4318 \
    -p 127.0.0.1:8123:8123 \
    ${API_PORTU:+-p "127.0.0.1:$API_PORTU:8000"} \
    -v "$(pwd)/.volumes/db:/data/db" \
    -v "$(pwd)/.volumes/ch_data:/var/lib/clickhouse" \
    -v "$(pwd)/.volumes/ch_logs:/var/log/clickhouse-server" \
    ${WEBHOOK_HOSTNAME_ALLOWLIST:+-e "WEBHOOK_HOSTNAME_ALLOWLIST=$WEBHOOK_HOSTNAME_ALLOWLIST"} \
    "${EK[@]}" \
    "clickhouse/clickstack-all-in-one:${SURUM}" "${KOMUT[@]}" >/dev/null

  echo "ClickStack ${SURUM} başlatıldı."
fi

# 1) Arayüz: container'ın kendi sağlık kontrolü "healthy" olana kadar bekle (en fazla 3 dakika).
printf "Arayüzün hazır olması bekleniyor"
for _ in $(seq 1 90); do
  [ "$(docker inspect -f '{{.State.Health.Status}}' clickstack)" = "healthy" ] && break
  printf "."
  sleep 2
done
if [ "$(docker inspect -f '{{.State.Health.Status}}' clickstack)" != "healthy" ]; then
  echo
  echo "ClickStack 3 dakika içinde hazır olmadı. Logları inceleyin: docker logs clickstack" >&2
  exit 1
fi
echo " hazır: http://localhost:8080"

# 2) Collector: yapılandırmasını hesap oluşturulduktan sonra arayüzden (OpAMP) alır.
#    Hesap yoksa veri kabul etmez; hesap varsa yeniden başlarken birkaç saniye bekletebilir.
if ! curl -s http://localhost:8080/api/installation | grep -q '"isTeamExisting":true'; then
  echo "Henüz hesap yok. Arayüzde hesap oluşturun; Collector ancak ondan sonra veri kabul eder."
  exit 0
fi
printf "Collector'ın hazır olması bekleniyor"
for _ in $(seq 1 60); do
  # Anahtarsız bir istek 401 alıyorsa Collector ayakta ve istekleri denetliyor demektir.
  KOD=$(curl -s -o /dev/null -w '%{http_code}' http://localhost:4318/v1/logs \
          -H 'Content-Type: application/json' -d '{}' || true)
  if [ "$KOD" = "401" ] || [ "$KOD" = "200" ]; then
    echo " hazır: http://localhost:4318 (OTLP/HTTP), localhost:4317 (OTLP/gRPC)"
    exit 0
  fi
  printf "."
  sleep 1
done
echo
echo "Collector 60 saniye içinde hazır olmadı. Logları inceleyin: docker logs clickstack" >&2
exit 1
