#!/usr/bin/env bash
# Kitabı web sitesi, PDF ve EPUB olarak derler. Çıktılar _yayin/ klasörüne yazılır:
#   _yayin/site/                       GitHub Pages'e yüklenen site
#   _yayin/<dosya_adi>.pdf  ve .epub   (site/indir/ altına da kopyalanır)
# Gerekenler: Docker ve Python 3. Diğer bütün araçlar sürümü sabitlenmiş Docker imajlarından gelir.
# Kullanım: araclar/yayin/derle.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
KOK="$PWD"
Y="$KOK/_yayin"
PANDOC=pandoc/core:3.14.0
MKDOCS=squidfunk/mkdocs-material:9.8.3
PLAYWRIGHT=mcr.microsoft.com/playwright:v1.66.1-noble
KULLANICI="$(id -u):$(id -g)"
DOSYA=$(python3 -c "import json; print(json.load(open('araclar/yayin/kitap.json'))['dosya_adi'])")

pandoc() { docker run --rm -u "$KULLANICI" -v "$Y/kitap:/data" "$PANDOC" "$@"; }
# Kapak ve PDF betiği (araclar/yayin/pdf.js) Playwright imajında, kendi paketleriyle çalışır
playwright() {
  docker run --rm -u "$KULLANICI" -e HOME=/tmp \
    -v "$KOK/araclar/yayin:/arac" -v "$Y:/yayin" -w /arac "$PLAYWRIGHT" "$@"
}
ORTAK=(--metadata-file=meta.yaml -f commonmark_x --toc --toc-depth=2)

echo "1) Kaynaklar hazırlanıyor"
rm -rf "$Y/site" "$Y/$DOSYA.pdf" "$Y/$DOSYA.epub"
python3 araclar/yayin/hazirla.py

echo "2) Kapak"
[ -d araclar/yayin/node_modules/pdf-lib ] || playwright npm ci --no-audit --no-fund --loglevel=error
playwright node /arac/pdf.js kapak /yayin

echo "3) EPUB"
pandoc kunye.md kitap.md "${ORTAK[@]}" -t epub3 --split-level=2 --epub-title-page=false \
  --epub-cover-image=kapak.png --css=epub.css \
  --epub-embed-font='yazitipleri/JetBrainsMono-*.ttf' -o kitap.epub
mv "$Y/kitap/kitap.epub" "$Y/$DOSYA.epub"

echo "4) PDF"
pandoc kitap.md "${ORTAK[@]}" -t html5 -s --section-divs \
  --css=yazitipleri.css --css=kapak.css --css=pdf.css \
  --include-before-body=kapak.html --include-before-body=kunye.html -o kitap.html
playwright node /arac/pdf.js pdf /yayin "/yayin/$DOSYA.pdf"

echo "5) Site"
mkdir -p "$Y/docs/indir"
cp "$Y/$DOSYA.pdf" "$Y/$DOSYA.epub" "$Y/docs/indir/"
cp "$Y/kitap/kapak.png" "$Y/docs/kapak.png"
# Material for MkDocs 5 Mayıs 2027'de bakım dışı kalıyor; sürüm sabit olduğu için derleme etkilenmez.
docker run --rm -u "$KULLANICI" -e HOME=/tmp -e NO_MKDOCS_2_WARNING=1 -v "$Y:/docs" "$MKDOCS" build --quiet

echo "Hazır:"
ls -lh "$Y/$DOSYA.pdf" "$Y/$DOSYA.epub" | awk '{print "   " $5 "\t" $NF}'
echo "   site: $Y/site/index.html"
