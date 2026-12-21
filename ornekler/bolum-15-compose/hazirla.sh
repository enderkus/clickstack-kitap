#!/usr/bin/env bash
# Bölüm 15: Compose kurulumu için gizli değerleri ve TLS sertifikasını üretir.
# Var olan .env ve sertifikaya dokunmaz (parolalar bir kez üretilir, sonra hep aynı kalır).
set -euo pipefail
cd "$(dirname "$0")"

rastgele() { openssl rand -hex "$1"; }

if [ -f .env ]; then
  echo ".env zaten var, dokunulmadı."
else
  touch .env && chmod 600 .env   # .env yalnızca sahibince okunabilsin
  cat > .env <<ENV
# Bölüm 15 — hazirla.sh tarafından $(date -u +%Y-%m-%d) tarihinde üretildi. Kaynak kontrolüne EKLEMEYİN.
CLICKSTACK_SURUM=2.49.0
CLICKHOUSE_SURUM=26.10.3.7-alpine
MONGO_SURUM=5.0.32-focal
NGINX_SURUM=1.30.9-alpine

# Dışarıya açılan portlar
UI_HTTPS_PORT=8443
OTLP_GRPC_PORT=4317
OTLP_HTTP_PORT=4318

# Arayüzün tarayıcıdan erişilen adresi
UI_ADRESI=https://localhost:8443

# Parolalar ve gizli anahtarlar
CH_YONETICI_SIFRE=$(rastgele 24)
CH_INGEST_SIFRE=$(rastgele 24)
CH_UI_SIFRE=$(rastgele 24)
MONGO_SIFRE=$(rastgele 24)
EXPRESS_SESSION_SECRET=$(rastgele 32)
ENV
  echo ".env üretildi (parolalar rastgele)."
fi

if [ -f tls/clickstack.crt ]; then
  echo "TLS sertifikası zaten var, dokunulmadı."
else
  mkdir -p tls && chmod 700 tls
  # Kendinden imzalı sertifika: yalnızca deneme içindir, tarayıcı uyarı verir.
  openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
    -keyout tls/clickstack.key -out tls/clickstack.crt \
    -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" 2>/dev/null
  chmod 600 tls/clickstack.key
  echo "Kendinden imzalı TLS sertifikası üretildi: tls/clickstack.crt"
fi
