// Bölüm 6 ekran görüntüleri: katalog servisinin log'ları, özel span'li trace, hata ayrıntısı.
// Ortam değişkenleri: TRACE_SATIS (başarılı satış trace'i), TRACE_STOKYOK (stok tükendi trace'i)
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-06';
fs.mkdirSync(DIZIN, { recursive: true });

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const id = k => { const s = sources.find(s => s.kind === k); return s.id || s._id; };
  const kapat = async () => { const b = page.getByRole('button', { name: 'Got it' }); if (await b.count()) await b.click(); };

  // 1) Logs kaynağında katalog servisi
  await page.goto(`${UI}/search?source=${id('log')}&where=${encodeURIComponent('ServiceName:"katalog"')}&whereLanguage=lucene`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2500);
  await kapat();
  await page.screenshot({ path: `${DIZIN}/01-katalog-loglari.png` });

  // 2) Başarılı satış trace'i: HTTP span'i > "stok düş" > UPDATE
  await page.goto(`${UI}/search?source=${id('trace')}&traceId=${process.env.TRACE_SATIS}`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(3000);
  await kapat();
  const stokSatiri = page.getByText('stok düş', { exact: false }).filter({ visible: true }).last();
  if (await stokSatiri.count()) { await stokSatiri.click(); await page.waitForTimeout(1500); }
  await page.screenshot({ path: `${DIZIN}/02-ozel-span.png` });

  // 3) Stok tükendi: hata durumundaki özel span, olay ve istisna
  await page.goto(`${UI}/search?source=${id('trace')}&traceId=${process.env.TRACE_STOKYOK}`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(3000);
  await kapat();
  const hataSatiri = page.getByText('stok düş', { exact: false }).filter({ visible: true }).last();
  if (await hataSatiri.count()) { await hataSatiri.click(); await page.waitForTimeout(1500); }
  await page.screenshot({ path: `${DIZIN}/03-stok-tukendi-hatasi.png` });
  console.log('Metin parçaları:', (await page.locator('body').innerText()).match(/(stok tükendi|exception|StokYok|Kitap 5 stokta yok)/g));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
