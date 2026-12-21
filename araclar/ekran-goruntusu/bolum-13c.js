// Bölüm 13 (3. adım): Alerts sayfası; ödeme alarmına "Re-notify every 5 minutes" ayarı.
const { UI, tarayici, girisYap, sayfaBilgisi } = require('./ortak');
const DIZIN = '/gorseller/bolum-13';
(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  await page.goto(UI + '/alerts', { waitUntil: 'networkidle' }); await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/05-alerts-sayfasi.png` });
  console.log('ALERTS', (await page.locator('main, body').first().innerText()).split('\n').filter(Boolean).slice(25, 60).join(' | '));
  if (process.env.TRACE_RENOTIFY) {
    const ss = (await (await page.request.get(UI + '/api/saved-search')).json()).find(s => s.name === 'Ödeme hataları');
    await page.goto(`${UI}/search/${ss.id || ss._id}`, { waitUntil: 'networkidle' }); await page.waitForTimeout(2500);
    await page.getByRole('button', { name: 'Alerts' }).click(); await page.waitForTimeout(1500);
    const dlg = page.locator('.mantine-Modal-content').first();
    console.log('DIALOG', (await dlg.innerText()).replace(/\n+/g, ' | ').slice(0, 400));
    await page.getByRole('tab', { name: /Alert 1/ }).click().catch(() => page.getByText('Alert 1').click());
    await page.waitForTimeout(1000);
    await page.getByText('Advanced Settings').click(); await page.waitForTimeout(800);
    await page.locator('input[name=renotifyIntervalMinutes]').fill(process.env.TRACE_RENOTIFY);
    await page.screenshot({ path: `${DIZIN}/03-gelismis-ayarlar.png` });
    console.log('MODAL DUGMELERI', JSON.stringify(await dlg.locator('button').allInnerTexts()));
    const kaydet = dlg.getByRole('button', { name: /Save|Update/ }).last();
    console.log('KAYDET', await kaydet.innerText());
    await kaydet.click(); await page.waitForTimeout(2500);
    console.log('BILDIRIM', (await page.locator('.mantine-Notification-root').allInnerTexts()).join(' | '));
    const a = await (await page.request.get(UI + '/api/alerts')).json();
    console.log(JSON.stringify((a.data || a).map(x => [x.name, x.renotifyIntervalMinutes, x.numConsecutiveWindows])));
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
