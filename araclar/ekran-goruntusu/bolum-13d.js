// Bölüm 13 (4. adım): webhook'un gövdesini özel bir şablonla değiştir.
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-13';
const GOVDE = `{
  "baslik": "{{title}}",
  "durum": "{{status}}",
  "deger": {{value}},
  "esik": {{threshold}},
  "pencere": "{{startTimeISO}} - {{endTimeISO}}",
  "not": "{{note}}",
  "baglanti": "{{link}}"
}`;
(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  await page.goto(UI + '/team?tab=webhooks', { waitUntil: 'networkidle' }); await page.waitForTimeout(2500);
  await page.getByText('Edit', { exact: true }).last().click(); await page.waitForTimeout(1500);
  const m = page.locator('form').filter({ hasText: 'Edit Webhook' }).last();
  // Adres güvenlik için maskeli gösterilir; değişmeden kalması için yeniden yazıyoruz
  await page.locator('input[name=url]').fill('http://webhook-alici:9000/clickstack');
  const editorler = page.locator('.cm-content');
  console.log('editör sayısı', await editorler.count());
  const govde = editorler.last();
  await govde.click(); await page.keyboard.press('Control+A'); await page.keyboard.press('Delete');
  await page.keyboard.insertText(GOVDE);
  await page.waitForTimeout(800);
  await govde.scrollIntoViewIfNeeded(); await page.mouse.wheel(0, 250); await page.waitForTimeout(500);
  await page.screenshot({ path: `${DIZIN}/06-ozel-govde.png` });
  const dugmeler = await page.locator('button').allInnerTexts();
  console.log('DUGMELER', JSON.stringify(dugmeler.filter(t => t.trim()).slice(-8)));
  await page.getByRole('button', { name: /Save Webhook|Update Webhook|Save/ }).last().click(); await page.waitForTimeout(2000);
  console.log('BILDIRIM', (await page.locator('.mantine-Notification-root').allInnerTexts()).join(' | '));
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
