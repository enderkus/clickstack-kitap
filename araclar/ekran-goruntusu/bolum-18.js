// Bölüm 18 ekran görüntüleri: API anahtarları, API ile oluşturulan dashboard,
// kurum anahtarı formu (oluşturmadan), Terraform export ve AI agents sayfaları.
const fs = require('fs');
const { chromium } = require('playwright');
const UI = process.env.UI_URL || 'http://localhost:8080';
const DIZIN = '/gorseller/bolum-18';
fs.mkdirSync(DIZIN, { recursive: true });
(async () => {
  const browser = await chromium.launch();
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, locale: 'en-US' });
  const page = await context.newPage();
  await page.goto(UI + '/login', { waitUntil: 'networkidle' });
  if (page.url().includes('/login')) {
    await page.fill('input[name=email]', 'admin@example.com');
    await page.fill('input[name=password]', 'Kitap-Sifre-2026!');
    await page.locator('button[type=submit]').click();
    await page.waitForURL(u => !u.toString().includes('/login'));
  }
  const ayar = async (sekme) => { await page.goto(`${UI}/team?tab=${sekme}`, { waitUntil: 'networkidle' }); await page.waitForTimeout(2000); };

  await ayar('api-keys');
  await page.screenshot({ path: `${DIZIN}/01-api-anahtarlari.png` });

  // Kurum anahtarı formu: yalnız External API kapsamı seçili; "Create"e basılmaz
  await page.getByRole('button', { name: 'Create API key' }).click(); await page.waitForTimeout(1000);
  await page.getByLabel('Description').fill('CI hattı (yalnız REST API)');
  await page.getByText('Restrict where this key can be used').click(); await page.waitForTimeout(500);
  await page.getByText('MCP server', { exact: true }).click(); await page.waitForTimeout(500);
  await page.screenshot({ path: `${DIZIN}/03-kurum-anahtari.png` });
  await page.getByRole('button', { name: 'Cancel' }).click();

  await ayar('terraform');
  await page.screenshot({ path: `${DIZIN}/04-terraform-export.png` });
  await ayar('mcp');
  await page.screenshot({ path: `${DIZIN}/05-yapay-zeka-ajanlari.png` });

  const panolar = await (await page.request.get(UI + '/api/dashboards')).json();
  const pano = panolar.find(d => d.name === 'Kitapçı — API ile oluşturuldu');
  if (pano) {
    await page.goto(`${UI}/dashboards/${pano.id || pano._id}`, { waitUntil: 'networkidle' }); await page.waitForTimeout(4000);
    await page.screenshot({ path: `${DIZIN}/02-api-ile-dashboard.png` });
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
