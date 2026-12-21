#!/usr/bin/env bash
# Bölüm 17: Helm kurulumu için gizli değerleri üretir.
#   1) gizli-degerler.yaml : ClickStack bileşenlerinin parolaları (şablonun varsayılanları herkesçe bilinir)
#   2) clickhouse-yonetici : ClickHouse "default" kullanıcısının parola özetini taşıyan Kubernetes Secret'ı
#      (parolanın kendisi clickhouse-yonetici-parolasi.txt dosyasında)
# Önce kubectl'in doğru kümeye bağlı olduğundan emin olun: kubectl config current-context
set -euo pipefail
cd "$(dirname "$0")"

ozet() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }

if [ ! -e gizli-degerler.yaml ]; then
  CH_SIFRE="$(openssl rand -hex 24)"
  APP_SIFRE="$(openssl rand -hex 24)"
  MONGO_SIFRE="$(openssl rand -hex 24)"
  touch gizli-degerler.yaml && chmod 600 gizli-degerler.yaml
  cat > gizli-degerler.yaml <<YAML
# Bu dosya parolalar içerir: paylaşmayın, kaynak kontrolüne eklemeyin.
clickstack:
  secrets:
    CLICKHOUSE_PASSWORD: "${CH_SIFRE}"       # collector'ın ClickHouse kullanıcısı (otelcollector)
    CLICKHOUSE_APP_PASSWORD: "${APP_SIFRE}"  # arayüzün ClickHouse kullanıcısı (app)
    MONGODB_PASSWORD: "${MONGO_SIFRE}"       # MongoDB kullanıcısı (hyperdx)

# ClickHouse kullanıcı tanımlarında parolanın kendisi yerine SHA-256 özetini kullan
# (operatörün oluşturduğu ConfigMap'te düz parola görünmesin).
clickhouse:
  cluster:
    spec:
      settings:
        extraUsersConfig:
          users:
            otelcollector:
              password: null
              password_sha256_hex: "$(ozet "$CH_SIFRE")"
            app:
              password: null
              password_sha256_hex: "$(ozet "$APP_SIFRE")"
YAML
  echo "gizli-degerler.yaml oluşturuldu."
else
  echo "gizli-degerler.yaml zaten var, dokunmuyorum."
fi

if kubectl get secret clickhouse-yonetici >/dev/null 2>&1; then
  echo "clickhouse-yonetici Secret'ı zaten var, dokunmuyorum."
else
  YONETICI_SIFRE="$(openssl rand -hex 24)"
  touch clickhouse-yonetici-parolasi.txt && chmod 600 clickhouse-yonetici-parolasi.txt
  echo "$YONETICI_SIFRE" > clickhouse-yonetici-parolasi.txt
  kubectl create secret generic clickhouse-yonetici --from-literal=parola-sha256="$(ozet "$YONETICI_SIFRE")"
  echo "Parola clickhouse-yonetici-parolasi.txt dosyasında."
fi
