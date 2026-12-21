// Bölüm 5: ClickHouse Play arayüzü
const fs = require('fs');
const { chromium } = require('playwright');
const DIZIN = '/gorseller/bolum-05';

(async () => {
  fs.mkdirSync(DIZIN, { recursive: true });
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto('http://localhost:8123/play', { waitUntil: 'networkidle' });
  await page.fill('#user', 'api');
  await page.fill('#password', 'api');
  await page.fill('#query', `SELECT ResourceAttributes['service.version'] AS surum,
       count() AS istek,
       countIf(StatusCode = 'Error') AS hata,
       round(quantile(0.95)(Duration) / 1e6) AS p95_ms
FROM otel_traces
WHERE ServiceName = 'odeme-api' AND SpanKind = 'Server'
GROUP BY surum ORDER BY surum`);
  await page.click('#run');
  await page.waitForSelector('#data-table td', { timeout: 15000 });
  await page.waitForTimeout(500);
  await page.screenshot({ path: `${DIZIN}/01-play-arayuzu.png` });
  console.log('Tablo:', (await page.locator('#data-table').innerText()).replace(/\s+/g, ' '));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
