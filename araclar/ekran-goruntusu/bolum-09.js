// Bölüm 9 ekran görüntüleri: Nginx log'ları ve içe aktarılan PostgreSQL dashboard'u (orijinal ve sum türüyle).
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-09';
const PANOLAR = '/ornekler/bolum-09-entegrasyonlar/panolar';
fs.mkdirSync(DIZIN, { recursive: true });

async function iceAktar(page, dosya, ad) {
  await page.goto(UI + '/dashboards/import', { waitUntil: 'networkidle' });
  await page.setInputFiles('input[type=file]', `${PANOLAR}/${dosya}`);
  await page.waitForTimeout(1500);
  if (ad) await page.fill('input[name=dashboardName]', ad);
  return page;
}

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const id = k => { const s = sources.find(s => s.kind === k); return s.id || s._id; };

  // 1) Nginx erişim log'ları
  await page.goto(`${UI}/search?source=${id('log')}&where=${encodeURIComponent('ServiceName:"nginx"')}&whereLanguage=lucene`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2500);
  await page.locator('table tbody tr').filter({ hasText: '/kitap/99' }).first().click();
  await page.waitForTimeout(1500);
  await page.screenshot({ path: `${DIZIN}/01-nginx-loglari.png` });

  // 2) İçe aktarma ekranı ve orijinal PostgreSQL dashboard'u
  await iceAktar(page, 'postgres-metrics-dashboard.json');
  await page.screenshot({ path: `${DIZIN}/02-ice-aktarma.png` });
  await page.getByRole('button', { name: 'Finish Import' }).click();
  await page.waitForURL(u => /\/dashboards\/[0-9a-f]{24}/.test(u.toString()), { timeout: 30000 });
  await page.waitForLoadState('networkidle'); await page.waitForTimeout(5000);
  await page.screenshot({ path: `${DIZIN}/03-postgres-orijinal.png` });

  // 3) Metrik türü sum yapılmış kopya
  await iceAktar(page, 'postgres-metrics-dashboard-sum.json', 'PostgreSQL Metrics (sum)');
  await page.getByRole('button', { name: 'Finish Import' }).click();
  await page.waitForURL(u => /\/dashboards\/[0-9a-f]{24}/.test(u.toString()), { timeout: 30000 });
  await page.waitForLoadState('networkidle'); await page.waitForTimeout(5000);
  await page.screenshot({ path: `${DIZIN}/04-postgres-sum.png` });

  // 4) Nginx dashboard'u: orijinal ve filtreli
  for (const [dosya, resim] of [['nginx-logs-dashboard.json', '05-nginx-orijinal.png'], ['nginx-logs-dashboard-filtreli.json', '06-nginx-filtreli.png']]) {
    await iceAktar(page, dosya);
    await page.getByRole('button', { name: 'Finish Import' }).click();
    await page.waitForURL(u => /\/dashboards\/[0-9a-f]{24}/.test(u.toString()), { timeout: 30000 });
    await page.waitForLoadState('networkidle'); await page.waitForTimeout(5000);
    await page.screenshot({ path: `${DIZIN}/${resim}` });
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
