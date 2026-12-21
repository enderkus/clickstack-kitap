// Bölüm 15 ekran görüntüleri: Compose kurulumu (https://localhost:8443).
const fs = require('fs');
const { chromium } = require('playwright');
const UI = process.env.TRACE_UI15 || 'https://localhost:8443';
const DIZIN = '/gorseller/bolum-15';
fs.mkdirSync(DIZIN, { recursive: true });
(async () => {
  const browser = await chromium.launch();
  // Kendinden imzalı sertifika: tarayıcı uyarısını bu deneme için yok sayıyoruz.
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, locale: 'en-US', ignoreHTTPSErrors: true });
  const page = await context.newPage();
  await page.goto(UI, { waitUntil: 'networkidle' });
  if (page.url().includes('/login')) {
    await page.screenshot({ path: `${DIZIN}/01-https-giris.png` });
    await page.fill('input[name=email]', 'admin@example.com');
    await page.fill('input[name=password]', 'Kitap-Sifre-2026!');
    await page.locator('button[type=submit]').click();
    await page.waitForURL(u => !u.toString().includes('/login'));
  }
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const log = sources.find(s => s.kind === 'log');
  await page.goto(`${UI}/search?source=${log.id || log._id}&where=${encodeURIComponent('ServiceName:"kurulum-testi"')}&whereLanguage=lucene&from=${Date.now() - 30 * 60000}&to=${Date.now()}&isLive=false`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/02-ilk-veri.png` });
  await page.goto(`${UI}/team?tab=connections`, { waitUntil: 'networkidle' }); await page.waitForTimeout(2000);
  await page.screenshot({ path: `${DIZIN}/03-baglanti.png` });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
