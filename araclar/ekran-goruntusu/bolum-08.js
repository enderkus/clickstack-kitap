// Bölüm 8 ekran görüntüsü: ajanın dosyadan okuyup maskelediği "eski" uygulama log'ları.
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-08';
fs.mkdirSync(DIZIN, { recursive: true });

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const id = k => { const s = sources.find(s => s.kind === k); return s.id || s._id; };
  await page.goto(`${UI}/search?source=${id('log')}&where=${encodeURIComponent('ServiceName:"eski-odeme"')}&whereLanguage=lucene`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2500);
  const b = page.getByRole('button', { name: 'Got it' }); if (await b.count()) await b.click();
  await page.locator('table tbody tr').filter({ hasText: 'Kart reddedildi' }).first().click();
  await page.waitForTimeout(1500);
  await page.screenshot({ path: `${DIZIN}/01-eski-uygulama-loglari.png` });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
