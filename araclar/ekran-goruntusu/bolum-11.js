// Bölüm 11 ekran görüntüleri: Event Deltas, trace şelalesi, servis haritası, olay desenleri.
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-11';
fs.mkdirSync(DIZIN, { recursive: true });

async function ch(page, sql) {
  const r = await page.request.post('http://localhost:8123/', {
    headers: { Authorization: 'Basic ' + Buffer.from('api:api').toString('base64') }, data: sql });
  return (await r.text()).trim();
}
const metin = async page => (await page.locator('body').innerText());

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const id = k => { const s = sources.find(s => s.kind === k); return s.id || s._id; };
  const T = Number(await ch(page, "SELECT toUnixTimestamp64Milli(max(Timestamp)) FROM otel_logs WHERE ServiceName = 'magaza-web'"));
  const aralik = `&from=${T - 62 * 60000}&to=${T + 2 * 60000}&isLive=false`;
  const ara = (kaynak, q, ek = '') => page.goto(`${UI}/search?source=${id(kaynak)}&where=${encodeURIComponent(q)}&whereLanguage=lucene${aralik}${ek}`, { waitUntil: 'networkidle' });

  // 1-2) Event Deltas
  await ara('trace', 'ServiceName:"odeme-api" SpanName:"POST /odeme"', '&mode=delta');
  await page.waitForTimeout(6000);
  await page.screenshot({ path: `${DIZIN}/01-event-deltas.png` });
  await page.mouse.move(1025, 108); await page.mouse.down();
  await page.mouse.move(1100, 160, { steps: 8 }); await page.mouse.move(1165, 212, { steps: 8 }); await page.mouse.up();
  await page.mouse.move(1300, 870);
  await page.waitForTimeout(6000);
  await page.screenshot({ path: `${DIZIN}/02-event-deltas-karsilastirma.png` });

  // 3) Zaman aşımına uğrayan bir trace
  await ara('trace', 'SpanName:"POST odeme-saglayici" Duration:>=5000000000');
  await page.waitForTimeout(3000);
  console.log('zaman asimi span sayisi', (await metin(page)).match(/([\d,]+) results?/)[1]);
  await page.locator('table tbody tr').first().click();
  await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/03-zaman-asimi-trace.png` });

  // 4) Servis haritası (yalnızca Demo Mağaza servisleri)
  const filtre = 'ServiceName:"magaza-web" OR ServiceName:"katalog-api" OR ServiceName:"sepet-api" OR ServiceName:"odeme-api"';
  await page.goto(`${UI}/service-map?source=${id('trace')}${aralik}`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  const kutu = page.getByPlaceholder(/Filter spans/);
  await kutu.click(); await kutu.fill(filtre); await page.keyboard.press('Enter');
  await page.keyboard.press('Escape'); await page.mouse.click(700, 850);
  await page.waitForTimeout(6000);
  await page.screenshot({ path: `${DIZIN}/04-servis-haritasi.png` });

  // 5) Olay desenleri: Türkçe log'lar
  await ara('log', 'ServiceName:"katalog-api" OR ServiceName:"odeme-api"', '&mode=pattern');
  await page.waitForTimeout(7000);
  await page.screenshot({ path: `${DIZIN}/05-olay-desenleri.png` });
  console.log('DESEN TR:', (await metin(page)).split('\n').filter(l => /<\*>/.test(l)).join(' | '));

  // 6) Olay desenleri: ASCII log'lar (karşılaştırma için)
  await ara('log', 'ServiceName:"magaza-web"', '&mode=pattern');
  await page.waitForTimeout(7000);
  await page.screenshot({ path: `${DIZIN}/06-olay-desenleri-ascii.png` });
  console.log('DESEN ASCII:', (await metin(page)).split('\n').filter(l => /<\*>/.test(l)).slice(0, 8).join(' | '));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
