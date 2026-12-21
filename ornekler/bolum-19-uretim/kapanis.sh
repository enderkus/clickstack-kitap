#!/bin/sh
# Bölüm 19: ClickStack all-in-one için düzgün kapanış sarmalayıcısı.
#
# İmajın kendi giriş betiği PID 1 olarak çalışır ve SIGTERM'i alt süreçlere iletmez;
# docker stop 10 saniye bekleyip her şeyi SIGKILL ile öldürür. Bu betik PID 1 olur,
# asıl giriş betiğini alt süreç olarak başlatır ve SIGTERM gelince bileşenleri sırayla durdurur:
#   1) Collector  -> bellekteki tamponunu ClickHouse'a yazar
#   2) Arayüz/API -> yeni istek almayı bırakır
#   3) ClickHouse ve MongoDB -> diske düzgünce yazıp kapanır
#
# Kullanım (baslat.sh bunu GUVENLI_KAPANIS=1 ile yapar):
#   docker run ... --stop-timeout 90 \
#     -v "$PWD/kapanis.sh:/etc/local/kapanis.sh:ro" \
#     --entrypoint sh clickhouse/clickstack-all-in-one:2.49.0 /etc/local/kapanis.sh

sh /etc/local/entry.sh &
GIRIS=$!

# calisiyor <desen>: komut satırı desene uyan, zombi olmayan bir süreç var mı?
calisiyor() {
  for p in $(pgrep -f "$1"); do
    durum=$(cut -d' ' -f3 "/proc/$p/stat" 2>/dev/null)
    [ -n "$durum" ] && [ "$durum" != Z ] && return 0
  done
  return 1
}

# bekle <desen> <en-fazla-saniye>
bekle() {
  i=0
  while calisiyor "$1" && [ "$i" -lt "$2" ]; do sleep 1; i=$((i + 1)); done
  echo "[kapanis]   $1: ${i} sn"
}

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

# Bir bileşen kendiliğinden çökerse giriş betiği biter; aynı kodla çık (imajın davranışı).
wait "$GIRIS"
KOD=$?
echo "[kapanis] giriş betiği $KOD koduyla bitti"
exit "$KOD"
