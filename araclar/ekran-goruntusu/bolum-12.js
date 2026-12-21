// Bölüm 12 ekran görüntüleri: Chart Explorer, formül, tile düzenleyici, içe aktarılan dashboard'lar.
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-12';
const PANOLAR = '/ornekler/bolum-12-dashboard/panolar';
fs.mkdirSync(DIZIN, { recursive: true });

async function ch(page, sql) {
  const r = await page.request.post('http://localhost:8123/', {
    headers: { Authorization: 'Basic ' + Buffer.from('api:api').toString('base64') }, data: sql });
  return (await r.text()).trim();
}
async function secenek(page, girdi, ad) {
  await girdi.click(); await page.getByRole('option', { name: ad, exact: true }).click(); await page.waitForTimeout(500);
}
async function grupla(page, ifade) {
  await page.getByText('SQL Columns').last().click({ force: true });
  await page.keyboard.type(ifade); await page.keyboard.press('Escape');
}
async function calistir(page) {
  await page.getByRole('button', { name: 'Run' }).last().click();
  await page.waitForLoadState('networkidle'); await page.waitForTimeout(3500);
}
async function iceAktar(page, dosya, aralik) {
  await page.goto(UI + '/dashboards/import', { waitUntil: 'networkidle' });
  await page.setInputFiles('input[type=file]', `${PANOLAR}/${dosya}`);
  await page.waitForTimeout(1500);
  await page.getByRole('button', { name: 'Finish Import' }).click();
  await page.waitForURL(u => /\/dashboards\/[0-9a-f]{24}/.test(u.toString()), { timeout: 30000 });
  const url = page.url().split('?')[0];
  await page.goto(url + aralik, { waitUntil: 'networkidle' });
  await page.waitForTimeout(8000);
  return url;
}

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  // Önceki çalıştırmadan kalan bölüm 12 dashboard'larını sil
  for (const d of await (await page.request.get(UI + '/api/dashboards')).json())
    if (/^(Demo Mağaza|Kitapçı) — /.test(d.name)) await page.request.delete(`${UI}/api/dashboards/${d.id || d._id}`);
  const T = Number(await ch(page, "SELECT toUnixTimestamp64Milli(max(Timestamp)) FROM otel_logs WHERE ServiceName = 'magaza-web'"));
  const demo = `?from=${T - 62 * 60000}&to=${T + 2 * 60000}`;

  // 1) İlk grafik: servislere göre istek sayısı
  await page.goto(UI + '/chart' + demo, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  await secenek(page, page.getByPlaceholder('Data Source'), 'Traces');
  await page.getByPlaceholder(/Search your events/).first().fill('SpanKind:"Server"');
  await grupla(page, 'ServiceName');
  await calistir(page);
  await page.screenshot({ path: `${DIZIN}/01-ilk-grafik.png` });
  await page.getByText('Generated SQL').click(); await page.waitForTimeout(1500);
  console.log('SQL1:\n' + (await page.locator('.cm-content').last().innerText()));

  // 2) p95 süre
  await page.goto(UI + '/chart' + demo, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  await secenek(page, page.getByPlaceholder('Data Source'), 'Traces');
  await secenek(page, page.locator('input[value="Count of Events"]').first(), '95th Percentile');
  const kolon = page.locator('.cm-content').first();
  await kolon.click(); await page.keyboard.press('Control+A'); await page.keyboard.type('Duration / 1e6'); await page.keyboard.press('Escape');
  await page.getByPlaceholder(/Search your events/).first().fill('SpanKind:"Server"');
  await grupla(page, 'ServiceName');
  await calistir(page);
  await page.screenshot({ path: `${DIZIN}/02-p95.png` });

  // 3) Formül: hata yüzdesi
  await page.goto(UI + '/chart' + demo, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  await secenek(page, page.getByPlaceholder('Data Source'), 'Traces');
  await page.getByText('Add Series').click(); await page.waitForTimeout(500);
  const w = page.getByPlaceholder(/Search your events/);
  await w.nth(0).fill('ServiceName:"magaza-web" SpanKind:"Server" StatusCode:"Error"');
  await w.nth(1).fill('ServiceName:"magaza-web" SpanKind:"Server"');
  await page.getByText('Add Formula').click(); await page.waitForTimeout(500);
  await page.locator('input[name="formulas.0.expression"]').fill('A / B * 100');
  await page.getByPlaceholder('Formula alias').fill('Hata yüzdesi');
  await page.getByText('Show input series').click({ force: true });
  await calistir(page);
  await page.mouse.move(840, 500); await page.mouse.wheel(0, 420); await page.waitForTimeout(1500);
  await page.screenshot({ path: `${DIZIN}/03-formul.png` });

  // 4) Dashboard: yeni tile düzenleyicisi
  await page.goto(UI + '/dashboards' + demo, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  await page.getByRole('button', { name: 'Add' }).click();
  await page.getByText('New Tile').click(); await page.waitForTimeout(2500);
  await page.screenshot({ path: `${DIZIN}/04-yeni-tile.png` });

  // 5) Demo Mağaza dashboard'u
  const demoUrl = await iceAktar(page, 'demo-magaza.json', demo);
  await page.screenshot({ path: `${DIZIN}/05-demo-pano.png` });
  await page.mouse.move(840, 600); await page.mouse.wheel(0, 760); await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/06-demo-pano-alt.png` });
  // Servis filtresi: odeme-api
  await page.goto(demoUrl + demo, { waitUntil: 'networkidle' }); await page.waitForTimeout(4000);
  await page.getByPlaceholder('Servis').click(); await page.waitForTimeout(1500);
  await page.getByRole('option', { name: 'odeme-api' }).click(); await page.keyboard.press('Escape');
  await page.waitForLoadState('networkidle'); await page.waitForTimeout(6000);
  await page.screenshot({ path: `${DIZIN}/07-servis-filtresi.png` });
  console.log('FILTRE URL', decodeURIComponent(page.url()));

  // 6) Kitapçı dashboard'u
  const bas = Date.parse(process.env.TRACE_KITAPCI_BAS), bit = Date.now() - 60000;
  await iceAktar(page, 'kitapci-altyapi.json', `?from=${bas}&to=${bit}`);
  await page.screenshot({ path: `${DIZIN}/08-kitapci-pano.png` });
  await page.mouse.move(840, 600); await page.mouse.wheel(0, 760); await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/09-kitapci-pano-alt.png` });
  // SQL tile düzenleyicisi
  await page.mouse.wheel(0, -2000); await page.waitForTimeout(1500);
  const baslik = page.getByText('Satılan kitaplar (SQL)', { exact: true });
  await baslik.hover(); await page.waitForTimeout(500);
  const kart = baslik.locator('xpath=ancestor::div[.//button][1]/..');
  const dugmeler = await page.evaluate(() => {
    const el = [...document.querySelectorAll('*')].find(e => e.textContent.trim() === 'Satılan kitaplar (SQL)' && e.children.length === 0);
    const y = el.getBoundingClientRect().y;
    return [...document.querySelectorAll('button')].map(b => b.getBoundingClientRect()).filter(r => Math.abs(r.y - y) < 15 && r.x > el.getBoundingClientRect().x).map(r => [r.x + r.width / 2, r.y + r.height / 2]);
  });
  const [mx, my] = dugmeler[dugmeler.length - 1];
  await page.mouse.click(mx, my); await page.waitForTimeout(800);
  console.log('MENU', JSON.stringify(await page.locator('[role=menuitem]').allInnerTexts()));
  await page.getByRole('menuitem', { name: /Edit/ }).click(); await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/10-sql-tile.png` });

  // 7) Hazır dashboard'lar ve şablonlar
  await page.goto(UI + '/dashboards/list', { waitUntil: 'networkidle' }); await page.waitForTimeout(2000);
  await page.screenshot({ path: `${DIZIN}/11-dashboard-listesi.png` });
  await page.goto(UI + '/dashboards/templates', { waitUntil: 'networkidle' }); await page.waitForTimeout(2000);
  await page.screenshot({ path: `${DIZIN}/12-sablonlar.png` });
  await page.goto(UI + '/services' + demo, { waitUntil: 'networkidle' }); await page.waitForTimeout(6000);
  await page.screenshot({ path: `${DIZIN}/13-services.png` });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
