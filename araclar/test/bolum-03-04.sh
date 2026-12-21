#!/usr/bin/env bash
# Bölüm 3 ve 4'ü sıfırdan, okuyucunun izleyeceği sırayla çalıştırır ve sonuçları denetler.
# Ekran görüntülerini de yeniden üretir.
# UYARI: bolum-03-ilk-kurulum/.volumes içindeki bütün verileri siler.
#
# Kullanım: araclar/test/bolum-03-04.sh
set -euo pipefail

KOK="$(cd "$(dirname "$0")/../.." && pwd)"
B3="$KOK/ornekler/bolum-03-ilk-kurulum"
B4="$KOK/ornekler/bolum-04-opentelemetry"
EG="$KOK/araclar/ekran-goruntusu"
HATA=0

adim()  { printf '\n\033[1m== %s\033[0m\n' "$*"; }
tamam() { printf '  \033[32m✓\033[0m %s\n' "$*"; }
hata()  { printf '  \033[31m✗\033[0m %s\n' "$*"; HATA=$((HATA+1)); }
sorgu() { docker exec clickstack clickhouse-client --query "$1"; }
bekle_sayi() {  # $1 = beklenen en az sayı, $2 = sorgu. Batch gecikmesi için 30 sn'ye kadar bekler.
  local n=0
  for _ in $(seq 1 15); do n=$(sorgu "$2"); [ "$n" -ge "$1" ] && break; sleep 2; done
  echo "$n"
}

adim "Bölüm 3: sıfırdan başlat"
"$B3/durdur.sh" --verileri-sil
rm -f "$EG/.oturum.json"
"$B3/baslat.sh"

adim "Bölüm 3: hesap oluştur ve ekran görüntüleri (kayıt, ilk ekran, API anahtarı)"
API_SATIRI=$("$EG/calistir.sh" bolum-03.js kayit | grep '^API_KEY=')
export CLICKSTACK_API_KEY="${API_SATIRI#API_KEY=}"
[ ${#CLICKSTACK_API_KEY} -eq 36 ] && tamam "API anahtarı alındı" || hata "API anahtarı alınamadı"

adim "Bölüm 3: Collector'ın hazır olmasını bekle (hesap sonrası OpAMP ile yeniden başlar)"
T0=$(date +%s)
for _ in $(seq 1 60); do
  KOD=$(curl -s -o /dev/null -w '%{http_code}' http://localhost:4318/v1/logs -H 'Content-Type: application/json' \
    -H "authorization: $CLICKSTACK_API_KEY" -d '{"resourceLogs":[]}' || true)
  [ "$KOD" = 200 ] && break; sleep 1
done
[ "$KOD" = 200 ] && tamam "Collector $(( $(date +%s)-T0 )) sn içinde hazır" || hata "Collector 60 sn içinde hazır olmadı"

adim "Bölüm 3: ikinci kayıt reddedilmeli"
KOD=$(curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/api/register/password \
  -H 'Content-Type: application/json' \
  -d '{"email":"ikinci@example.com","password":"Kitap-Sifre-2026!","confirmPassword":"Kitap-Sifre-2026!"}')
[ "$KOD" = 409 ] && tamam "ikinci kayıt 409" || hata "ikinci kayıt $KOD döndü (beklenen 409)"

adim "Bölüm 3: log gönder"
C=$("$B3/test-logu-gonder.sh"); [[ "$C" == *"200 OK"* ]] && tamam "1. log 200" || hata "1. log: $C"
C=$("$B3/test-logu-gonder.sh" "Merhaba ClickStack! Bu ikinci mesajım."); [[ "$C" == *"200 OK"* ]] && tamam "2. log 200" || hata "2. log: $C"
C=$("$B3/test-logu-gonder.sh" "Üçüncü mesaj: Türkçe karakterler çalışıyor mu? ğüşıöç"); [[ "$C" == *"200 OK"* ]] && tamam "3. log 200" || hata "3. log: $C"
C=$(CLICKSTACK_API_KEY=yanlis-anahtar "$B3/test-logu-gonder.sh" || true)
[[ "$C" == *"401 Unauthorized"* ]] && tamam "yanlış anahtar 401" || hata "yanlış anahtar: $C"

N=$(bekle_sayi 3 "SELECT count() FROM otel_logs WHERE ServiceName='ilk-servisim'")
[ "$N" -eq 3 ] && tamam "otel_logs içinde 3 kayıt" || hata "otel_logs içinde $N kayıt (beklenen 3)"
S=$(sorgu "SELECT DISTINCT SeverityText FROM otel_logs WHERE ServiceName='ilk-servisim'")
[ "$S" = info ] && tamam "seviye 'info' (küçük harf)" || hata "seviye '$S'"
"$B3/clickhouse-sorgu.sh"

adim "Bölüm 3: arama ve Team settings ekran görüntüleri"
C=$("$EG/calistir.sh" bolum-03.js arama); [[ "$C" == *true* ]] && tamam "arama sonucu arayüzde görünüyor" || hata "arama sonucu görünmedi"
"$EG/calistir.sh" bolum-03.js takim >/dev/null && tamam "Team settings görüntüleri" || hata "Team settings"

adim "Bölüm 3: kalıcılık (container sil, yeniden başlat)"
"$B3/durdur.sh"
"$B3/baslat.sh"
N=$(sorgu "SELECT count() FROM otel_logs WHERE ServiceName='ilk-servisim'")
[ "$N" -eq 3 ] && tamam "yeniden başlatma sonrası 3 kayıt" || hata "yeniden başlatma sonrası $N kayıt"
I=$(curl -s http://localhost:8080/api/installation)
[ "$I" = '{"isTeamExisting":true}' ] && tamam "hesap korunmuş" || hata "kurulum durumu: $I"

adim "Bölüm 4: trace ve bağlı log"
CIKTI=$("$B4/trace-ve-log-gonder.sh"); echo "$CIKTI"
TID=$(echo "$CIKTI" | awk '/Trace ID:/{print $3}')
N=$(bekle_sayi 2 "SELECT count() FROM otel_traces WHERE TraceId='$TID'")
[ "$N" -eq 2 ] && tamam "trace'te 2 span" || hata "trace'te $N span"
K=$(sorgu "SELECT groupArray(SpanKind) FROM (SELECT SpanKind FROM otel_traces WHERE TraceId='$TID' ORDER BY SpanName)")
[ "$K" = "['Server','Client']" ] && tamam "span türleri Server/Client" || hata "span türleri $K"
D=$(sorgu "SELECT groupArray(Duration) FROM (SELECT Duration FROM otel_traces WHERE TraceId='$TID' ORDER BY Duration DESC)")
[ "$D" = "[180000000,120000000]" ] && tamam "süreler 180 ms / 120 ms" || hata "süreler $D"
N=$(bekle_sayi 1 "SELECT count() FROM otel_logs WHERE TraceId='$TID'")
[ "$N" -eq 1 ] && tamam "trace'e bağlı 1 log" || hata "trace'e bağlı $N log"

adim "Bölüm 4: metrikler"
"$B4/metrik-gonder.sh" 3
"$B4/metrik-gonder.sh" 2
N=$(bekle_sayi 5 "SELECT count() FROM otel_metrics_gauge WHERE MetricName='kuyruk.uzunlugu'")
[ "$N" -eq 5 ] && tamam "gauge: 5 ölçüm" || hata "gauge: $N ölçüm"
N=$(bekle_sayi 5 "SELECT count() FROM otel_metrics_sum WHERE MetricName='siparis.sayisi' AND IsMonotonic AND AggregationTemporality=2")
[ "$N" -eq 5 ] && tamam "sum: 5 ölçüm, monoton, kümülatif" || hata "sum: $N ölçüm"

adim "Bölüm 4: telemetrygen"
"$B4/telemetrygen.sh"
for s in vitrin sepet odeme; do
  N=$(bekle_sayi 90 "SELECT count() FROM otel_logs WHERE ServiceName='$s'")
  [ "$N" -ge 90 ] && tamam "$s: $N log" || hata "$s: $N log (beklenen ~100)"
done
N=$(bekle_sayi 90 "SELECT count() FROM otel_traces WHERE ServiceName='odeme' AND StatusCode='Error'")
[ "$N" -ge 90 ] && tamam "odeme: $N hatalı span" || hata "odeme: $N hatalı span"
N=$(bekle_sayi 90 "SELECT count() FROM otel_metrics_histogram WHERE MetricName='http.server.duration'")
[ "$N" -ge 90 ] && tamam "histogram: $N ölçüm" || hata "histogram: $N ölçüm"

adim "Bölüm 4: ekran görüntüleri"
"$EG/calistir.sh" bolum-04.js && tamam "bölüm 4 görüntüleri"

echo
if [ "$HATA" -eq 0 ]; then echo "SONUÇ: Bütün denetimler geçti."; else echo "SONUÇ: $HATA denetim başarısız."; exit 1; fi
