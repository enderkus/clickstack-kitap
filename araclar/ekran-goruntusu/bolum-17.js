// Bölüm 17 ekran görüntüleri: Helm ile kurulan ClickStack (kubectl port-forward svc/clickstack-app 3000:3000).
const fs = require('fs');
const { chromium } = require('playwright');
const UI = process.env.TRACE_UI17 || 'http://localhost:3000';
const DIZIN = '/gorseller/bolum-17';
fs.mkdirSync(DIZIN, { recursive: true });
(async () => {
  const browser = await chromium.launch();
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, locale: 'en-US' });
  const page = await context.newPage();
  await page.goto(UI, { waitUntil: 'networkidle' });
  if (page.url().includes('/login')) {
    await page.fill('input[name=email]', 'admin@example.com');
    await page.fill('input[name=password]', 'Kitap-Sifre-2026!');
    await page.locator('button[type=submit]').click();
    await page.waitForURL(u => !u.toString().includes('/login'));
  }
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const log = sources.find(s => s.kind === 'log');
  await page.goto(`${UI}/search?source=${log.id || log._id}&where=${encodeURIComponent('ServiceName:"kubernetes-testi"')}&whereLanguage=lucene&from=${Date.now() - 30 * 60000}&to=${Date.now()}&isLive=false`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(3000);
  console.log('kayit gorundu:', await page.getByText('Merhaba Kubernetes!').first().isVisible().catch(() => false));
  await page.screenshot({ path: `${DIZIN}/01-kumeden-gelen-log.png` });
  await page.goto(`${UI}/team?tab=connections`, { waitUntil: 'networkidle' }); await page.waitForTimeout(2000);
  await page.screenshot({ path: `${DIZIN}/02-baglanti.png` });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
