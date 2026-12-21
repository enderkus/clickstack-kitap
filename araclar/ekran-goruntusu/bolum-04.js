// Bölüm 4 ekran görüntüleri: trace'e bağlı log, trace şelalesi (waterfall), metrik grafiği.
const fs = require('fs');
const { UI, tarayici, girisYap, sayfaBilgisi } = require('./ortak');
const DIZIN = '/gorseller/bolum-04';
fs.mkdirSync(DIZIN, { recursive: true });

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const id = k => { const s = sources.find(s => s.kind === k); return s.id || s._id; };

  // 1) Trace'e bağlı log
  await page.goto(`${UI}/search?source=${id('log')}&where=${encodeURIComponent('"Sipariş oluşturuldu"')}&whereLanguage=lucene`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  await page.locator('table tbody tr').first().click();
  await page.waitForTimeout(1500);
  const gotIt = page.getByRole('button', { name: 'Got it' });
  if (await gotIt.count()) await gotIt.click();
  await page.waitForTimeout(500);
  await page.screenshot({ path: `${DIZIN}/01-tracee-bagli-log.png` });

  // 2) View Trace -> şelale görünümü
  await page.getByText('View Trace').first().click();
  await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/02-trace-selale.png` });
  // 3) Traces kaynağı: telemetrygen'in ürettiği trace'ler
  await page.goto(`${UI}/search?source=${id('trace')}&where=${encodeURIComponent('ServiceName:odeme OR ServiceName:vitrin')}&whereLanguage=lucene`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${DIZIN}/03-traces-kaynagi.png` });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
