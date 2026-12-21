// Bölüm 13 (1. adım): yerel webhook'u tanımla, "Ödeme hataları" aramasına alarm ekle.
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-13';
fs.mkdirSync(DIZIN, { recursive: true });
(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const ss = (await (await page.request.get(UI + '/api/saved-search')).json()).find(s => s.name === 'Ödeme hataları');
  await page.goto(`${UI}/search/${ss.id || ss._id}`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(2500);
  await page.getByRole('button', { name: 'Alerts' }).click();
  await page.waitForTimeout(1500);
  // Koşul: 1 dakikada en az 10 satır
  await page.locator('input[name=threshold]').fill('10');
  await page.locator('select[name=interval]').selectOption({ label: '1 minute' }).catch(async () => {
    console.log('select bulunamadı, seçenekler:', await page.locator('select[name=interval] option').allInnerTexts());
  });
  // Webhook ekle
  await page.getByText('Add New Incoming Webhook').click(); await page.waitForTimeout(1500);
  await page.getByText('Generic', { exact: true }).click(); await page.waitForTimeout(800);
  await page.locator('input[name=name]').fill('Yerel alıcı');
  await page.locator('input[name=url]').fill('http://webhook-alici:9000/clickstack');
  await page.locator('input[name=description]').fill('Bölüm 13 deneme alıcısı');
  const m = page.locator('.mantine-Modal-content').last();
  console.log('GENERIC', (await m.innerText()).replace(/\n+/g, ' | ').slice(0, 1500));
  await page.screenshot({ path: `${DIZIN}/02-webhook.png` });
  await page.getByRole('button', { name: 'Test Webhook' }).click(); await page.waitForTimeout(3000);
  console.log('TEST SONRASI', (await page.locator('.mantine-Notification-root, [role=alert]').allInnerTexts()).join(' | '));
  await page.getByRole('button', { name: 'Add Webhook' }).click(); await page.waitForTimeout(2000);
  await page.screenshot({ path: `${DIZIN}/01-alarm-penceresi.png` });
  const dlg = page.locator('.mantine-Modal-content').first();
  console.log('ALARM', (await dlg.innerText()).replace(/\n+/g, ' | ').slice(0, 900));
  await page.getByRole('button', { name: 'Create alert' }).click(); await page.waitForTimeout(2500);
  console.log('OLUSTURULDU', (await page.locator('.mantine-Notification-root, [role=alert]').allInnerTexts()).join(' | '));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
