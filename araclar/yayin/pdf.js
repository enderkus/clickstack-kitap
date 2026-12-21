// Kitabın kapak görselini (EPUB için) ve PDF'ini Chromium ile üretir.
// Kullanım: node pdf.js kapak <yayın-klasörü>
//           node pdf.js pdf <yayın-klasörü> <çıktı.pdf>
// derle.sh bu betiği Playwright Docker imajında çalıştırır.
const path = require('path');
const fs = require('fs');
const { chromium } = require('playwright');
const { PDFDocument } = require('pdf-lib');

const [, , is, klasor, cikti] = process.argv;
const AYAR = JSON.parse(fs.readFileSync(path.join(__dirname, 'kitap.json'), 'utf8'));
const MM = 96 / 25.4;   // 1 mm kaç CSS pikseli

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();

  if (is === 'kapak') {
    // EPUB mağazalarının önerdiği 1:1,6 oranında kapak
    await page.setViewportSize({ width: 1600, height: 2560 });
    await page.goto('file://' + path.join(klasor, 'kitap', 'kapak-sayfa.html'));
    await page.evaluate(() => document.fonts.ready);
    await page.screenshot({ path: path.join(klasor, 'kitap', 'kapak.png') });
  } else if (is === 'pdf') {
    // Ekran genişliğini A4 metin alanına (210 - 2 x 20 mm) eşitleyip geniş kod bloklarını ölçüyoruz
    await page.setViewportSize({ width: Math.round(170 * MM), height: 1200 });
    await page.emulateMedia({ media: 'print' });
    await page.goto('file://' + path.join(klasor, 'kitap', 'kitap.html'), { waitUntil: 'load' });
    await page.evaluate(() => document.fonts.ready);
    const sonuc = await page.evaluate(() => {
      // Satırları sığmayan kod bloklarının yazısını küçült (en az 6,4 pt); yine sığmazsa satırı kaydır
      const enKucuk = 6.4 * 96 / 72;
      let kucultulen = 0, kaydirilan = 0;
      for (const pre of document.querySelectorAll('pre')) {
        if (pre.scrollWidth <= pre.clientWidth) continue;
        const boyut = parseFloat(getComputedStyle(pre).fontSize);
        const yeni = Math.max(enKucuk, boyut * (pre.clientWidth / pre.scrollWidth) * 0.98);
        pre.style.fontSize = yeni + 'px';
        kucultulen++;
        if (pre.scrollWidth > pre.clientWidth) {
          pre.style.whiteSpace = 'pre-wrap';
          pre.style.overflowWrap = 'anywhere';
          kaydirilan++;
        }
      }
      const kirik = [...document.querySelectorAll('img')].filter(i => !i.complete || i.naturalWidth === 0).map(i => i.src);
      return { kucultulen, kaydirilan, kirik };
    });
    if (sonuc.kirik.length) throw new Error('Yüklenemeyen görseller: ' + sonuc.kirik.join(', '));
    console.log(`   ${sonuc.kucultulen} kod bloğunun yazısı küçültüldü, ${sonuc.kaydirilan} tanesinde satırlar kaydırıldı`);
    const pdf = await page.pdf({ preferCSSPageSize: true, printBackground: true, outline: true, tagged: true });
    // Chromium yalnızca başlığı yazar; yazar, konu ve dil bilgilerini pdf-lib ile ekliyoruz
    const belge = await PDFDocument.load(pdf, { updateMetadata: false });
    belge.setTitle(AYAR.baslik);
    belge.setSubject(AYAR.alt_baslik);
    if (AYAR.yazar) belge.setAuthor(AYAR.yazar);
    belge.setKeywords(['ClickStack', 'ClickHouse', 'OpenTelemetry', 'gözlemlenebilirlik', 'observability']);
    belge.setLanguage('tr-TR');
    fs.writeFileSync(cikti, await belge.save({ useObjectStreams: false }));
  } else {
    throw new Error('Kullanım: node pdf.js kapak|pdf <klasör> [çıktı.pdf]');
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
