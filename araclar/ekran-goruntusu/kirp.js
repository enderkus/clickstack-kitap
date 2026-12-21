// Bir PNG'nin belirli bir bölgesini kırpar: node kirp.js <girdi> <çıktı> x y genişlik yükseklik
const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const [girdi, cikti, x, y, w, h] = process.argv.slice(2);
  const veri = fs.readFileSync(girdi).toString('base64');
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.setContent(`<body style="margin:0"><img src="data:image/png;base64,${veri}"></body>`);
  await page.screenshot({ path: cikti, clip: { x: +x, y: +y, width: +w, height: +h } });
  await browser.close();
})();
