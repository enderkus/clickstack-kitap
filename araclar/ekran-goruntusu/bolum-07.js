// Bölüm 7 ekran görüntüleri: iki servisli (web -> katalog) dağıtık trace ve service map.
// Ortam değişkeni: TRACE_SEPET (web servisinde POST /sepet isteğinin trace'i)
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-07';
fs.mkdirSync(DIZIN, { recursive: true });

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const id = k => { const s = sources.find(s => s.kind === k); return s.id || s._id; };
  const kapat = async () => { const b = page.getByRole('button', { name: 'Got it' }); if (await b.count()) await b.click(); };

  // 1) Dağıtık trace
  await page.goto(`${UI}/search?source=${id('trace')}&traceId=${process.env.TRACE_SEPET}`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(3000);
  await kapat();
  const satir = page.getByText('satin-al', { exact: false }).filter({ visible: true }).last();
  if (await satir.count()) { await satir.click(); await page.waitForTimeout(1500); }
  await page.screenshot({ path: `${DIZIN}/01-dagitik-trace.png` });

  // 2) Service map: yalnızca Kitapçı servisleri
  await page.goto(`${UI}/service-map?source=${id('trace')}`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  const filtre = page.getByPlaceholder(/Filter spans/);
  await filtre.fill('ServiceName:"web" OR ServiceName:"katalog"');
  await filtre.press('Enter');
  await page.waitForTimeout(1000);
  await filtre.press('Escape');
  await page.mouse.click(1200, 800);   // açılır öneri kutusunu kapat
  await page.waitForTimeout(2500);
  await page.screenshot({ path: `${DIZIN}/02-service-map.png` });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
