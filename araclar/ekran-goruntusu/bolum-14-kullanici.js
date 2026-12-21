// Bölüm 14: vitrinde bir kullanıcının gezinmesini taklit eder (oturum kaydı üretmek için).
const { chromium } = require('playwright');
const VITRIN = process.env.TRACE_VITRIN || 'http://localhost:8090';
const bekle = ms => new Promise(r => setTimeout(r, ms));
(async () => {
  const browser = await chromium.launch();
  const page = await (await browser.newContext({ viewport: { width: 1280, height: 800 }, locale: 'tr-TR' })).newPage();
  page.on('console', m => console.log(`[tarayıcı ${m.type()}] ${m.text()}`));
  page.on('pageerror', e => console.log(`[sayfa hatası] ${e.message}`));
  await page.goto(VITRIN, { waitUntil: 'networkidle' });
  await page.getByText('İnce Memed').waitFor();
  await bekle(1500);
  await page.locator('[data-ayrinti="1"]').click(); await bekle(1500);
  if (process.env.TRACE_GIRIS !== '0') { await page.getByRole('button', { name: 'Giriş yap' }).click(); await bekle(1500); }
  await page.locator('[data-al="3"]').click(); await bekle(2000);
  await page.locator('[data-al="5"]').click(); await bekle(2000);
  await page.locator('#eposta').pressSequentially('ayse@example.com', { delay: 60 });
  await page.getByRole('button', { name: 'Kaydol' }).click(); await bekle(1500);
  await page.getByRole('button', { name: 'Uygula' }).click(); await bekle(1500);
  await page.getByRole('button', { name: 'Satış raporu' }).click(); await bekle(4000);
  const oturum = await page.evaluate(() => Object.entries(localStorage).map(([k, v]) => `${k}=${v.slice(0, 120)}`).join('\n'));
  console.log('localStorage:\n' + oturum);
  await bekle(12000);   // SDK'nın tamponundaki veriyi göndermesi için
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
