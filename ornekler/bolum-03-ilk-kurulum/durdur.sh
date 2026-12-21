#!/usr/bin/env bash
# Bölüm 3 — Container'ı durdurur ve siler. Veriler .volumes/ içinde kalır.
# Verileri de silmek için:  ./durdur.sh --verileri-sil
set -euo pipefail
cd "$(dirname "$0")"

if docker ps -a --format '{{.Names}}' | grep -qx clickstack; then
  # 'docker rm -f' container'ı SIGKILL ile öldürür ve tampondaki veriyi kaybettirir (Bölüm 19).
  # Önce düzgünce durdurup sonra siliyoruz.
  docker stop clickstack >/dev/null
  docker rm clickstack >/dev/null
  echo "Container silindi."
else
  echo "Bir 'clickstack' container'ı yok."
fi

if [[ "${1:-}" == "--verileri-sil" ]]; then
  # Dosyalar container içindeki kullanıcılara ait olduğundan silme işlemini de bir container yapar.
  docker run --rm -v "$(pwd)":/w alpine:3.23 rm -rf /w/.volumes
  echo ".volumes/ silindi. Bir sonraki başlatmada her şey sıfırdan kurulur (hesap dahil)."
fi
