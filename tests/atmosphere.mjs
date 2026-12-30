// Standalone browser check. Same Playwright setup as liz-stage-motion.mjs.
import assert from 'node:assert/strict';
import {mkdir} from 'node:fs/promises';
import {createRequire} from 'node:module';

const require = createRequire(import.meta.url);
const {chromium} = require(process.env.PLAYWRIGHT_MODULE || 'playwright');
const out = process.argv[2];
if (out) await mkdir(out, {recursive:true});
const browser = await chromium.launch({executablePath: process.env.CHROMIUM_PATH});
try {
  const page = await browser.newPage({viewport: {width: 1440, height: 900}});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  page.setDefaultTimeout(5000);
  await page.goto(new URL('../docs/preview.html?cinema=1', import.meta.url).href);
  const scene = page.locator('#agy-atmosphere');
  const editor = page.locator('textarea');
  const idle = scene.locator('.kaze-left,.kaze-right');
  await scene.waitFor();
  for (const [name, animation] of [['1-Liz', 'kaze-spot'], ['Itachi', 'kaze-drift']]) {
    // Intentionally keep the Liz bubble when switching the wallpaper.
    await page.selectOption('[name=main]', name);
    assert.equal(await scene.count(), 1);
    assert.equal(await scene.getAttribute('data-preset'), name);
    assert.deepEqual(await idle.evaluateAll(els => els.map(el => getComputedStyle(el).animationName)),
      [animation, animation]);
    assert.equal(await scene.evaluate(el => getComputedStyle(el).pointerEvents), 'none');
    const set = await scene.locator('.kaze-set').boundingBox();
    const bounds = await scene.boundingBox();
    assert.equal(set.width, bounds.width);
    assert.ok(Math.abs(set.y + set.height - bounds.y - bounds.height) < 1);
    const accent = scene.locator('.kaze-accent');
    assert.equal(await accent.evaluate(el => getComputedStyle(el).animationName),
      name === '1-Liz' ? 'kaze-wave' : 'kaze-corona');
    await page.click('#original');
    assert.equal(await scene.isVisible(), false);
    await page.click('#original');
    await page.click('[data-demo=thinking]');
    await page.waitForSelector('#agy-atmosphere[data-thinking]');
    await page.click('[data-demo=done]');
    await page.waitForSelector('#agy-atmosphere[data-cue="done"]:not([data-thinking])');
    assert.equal(await scene.evaluate(el => getComputedStyle(el, '::after').animationName), 'kaze-incoming');
    await page.click('[data-demo=reset]');
    if (name === 'Itachi') {
      const tide = () => scene.locator('.kaze-set').evaluate(el =>
        getComputedStyle(el, '::after').animationPlayState);
      assert.equal(await tide(), 'running');
      await editor.focus();
      assert.equal(await tide(), 'paused');
      await editor.blur();
    }
    await editor.fill('Kiểm tra');
    assert.equal(await accent.evaluate(el => getComputedStyle(el).animationPlayState), 'paused');
    assert.deepEqual(await idle.evaluateAll(els => els.map(el => getComputedStyle(el).animationPlayState)),
      ['paused', 'paused']);
    await editor.press('Shift+Enter');
    assert.equal(await scene.getAttribute('data-cue'), null);
    await editor.press('Enter');
    await page.waitForSelector('#agy-atmosphere[data-cue="send"]');
    await page.waitForSelector('#agy-atmosphere:not([data-cue])');
    await editor.blur();
    assert.deepEqual(await idle.evaluateAll(els => els.map(el => getComputedStyle(el).animationPlayState)),
      ['running', 'running']);
  }
  if (out) {
    for (const name of ['1-Liz','Itachi']) {
      await page.selectOption('[name=main]', name);
      await page.selectOption('[name=bubble]', name);
      await page.waitForFunction(() => document.querySelector('.liz-cat-hit, .itachi-crow-hit'));
      await page.waitForTimeout(550);
      await page.locator('.agy-shell').screenshot({path:out + '/' + name + '.png'});
      await page.locator('.liz-cat-hit, .itachi-crow-hit').dblclick();
      await page.waitForSelector('#agy-atmosphere[data-cue="burst"]');
      await page.waitForTimeout(480);
      await page.locator('.agy-shell').screenshot({path:out + '/' + name + '-burst.png'});
    }
  }
  await page.uncheck('[name=cinema]');
  for (const selector of ['pre', '.md-table-scroll']) {
    await page.locator(selector).first().focus();
    await page.waitForSelector('#agy-atmosphere[data-quiet]');
  }
  await page.locator('select[name=main]').focus();
  await page.waitForSelector('#agy-atmosphere:not([data-quiet])');
  for (const [name, art] of [['1-Liz', '1-liz-encore.svg'], ['Itachi', 'itachi-flight.svg']]) {
    await page.selectOption('[name=main]', name);
    await page.selectOption('[name=bubble]', name);
    await page.click('[data-action=dblclick]');
    await page.waitForSelector('#agy-atmosphere[data-cue="burst"]');
    const echo = scene.locator('.kaze-echo');
    assert.ok(await echo.evaluate((el, art) => getComputedStyle(el).backgroundImage.includes(art), art));
    if (name === 'Itachi') {
      assert.equal(await scene.evaluate(el => getComputedStyle(el, '::after').animationName), 'itachi-far-flight');
      assert.equal(await scene.locator('.kaze-accent').evaluate(el =>
        getComputedStyle(el, '::after').animationName), 'itachi-orbit');
    }
    await page.click('[data-action=longpress]');
    await page.waitForSelector('#agy-atmosphere[data-cue="finale"]');
    await page.waitForSelector('#agy-atmosphere:not([data-cue])');
  }
  await page.click('[data-action=done]');
  await page.waitForSelector('#agy-atmosphere[data-cue="done"]');
  await page.emulateMedia({reducedMotion: 'reduce'});
  await scene.waitFor({state:'hidden'});
  await page.emulateMedia({reducedMotion: 'no-preference', contrast: 'more'});
  await scene.waitFor({state:'hidden'});
  await page.emulateMedia({contrast: 'no-preference'});
  await scene.waitFor();
  const modes = page.locator('[name=atmosphere]');
  await modes.selectOption('off');
  assert.equal(await scene.isVisible(), false);
  await modes.selectOption('reactive');
  await page.reload();
  await scene.waitFor();
  assert.equal(await scene.getAttribute('data-mode'), 'reactive');
  assert.equal(await idle.first().isVisible(), false);
  await page.click('[data-action=send]');
  await page.waitForSelector('#agy-atmosphere[data-cue="send"]');
  await modes.selectOption('soft');
  assert.equal(await idle.first().evaluate(el => getComputedStyle(el).animationDuration), '32s');
  await modes.selectOption('cinematic');
  await page.check('[name=minimal]');
  await page.setViewportSize({width:390, height:844});
  assert.equal(await scene.locator('.kaze-left').isVisible(), false);
  assert.equal(await scene.locator('.kaze-right').isVisible(), true);
  await page.check('[name=cinema]');
  for (const width of [320, 390, 768, 1024]) {
    await page.setViewportSize({width, height:900});
    const sizes = await scene.locator('.kaze-set').evaluate(el => [
      getComputedStyle(el).backgroundSize, getComputedStyle(el, '::after').backgroundSize
    ]);
    assert.equal(sizes[0], sizes[1], 'shore and reflection share crop at ' + width);
    if (width <= 390) assert.notEqual(sizes[0], '100% 100%');
    if (out && width === 390) {
      await page.locator('.agy-shell').screenshot({path:out + '/Itachi-portrait.png'});
    }
  }
  assert.deepEqual(errors, []);
  console.log('Atmosphere preview passed');
} finally {
  await browser.close();
}
