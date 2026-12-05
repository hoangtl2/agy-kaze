// Standalone: node tests/itachi-crow-motion.mjs [capture-directory]
// Requires Playwright with its Chromium headless shell. No server or npm install in the theme.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { mkdir, mkdtemp, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const { chromium } = require(process.env.PLAYWRIGHT_MODULE || 'playwright');
const root = fileURLToPath(new URL('../', import.meta.url));
const out = process.argv[2] || await mkdtemp(path.join(tmpdir(), 'itachi-crow-'));
await mkdir(out, {recursive: true});
const report = {widths: {}};
const launch = {executablePath: process.env.CHROMIUM_PATH};
const browser = await chromium.launch({...launch, args: [
  '--enable-begin-frame-control', '--run-all-compositor-stages-before-draw',
]});

async function preview(browser, width) {
  const page = await browser.newPage({viewport: {width: 1300, height: 900}});
  await page.route('**/*', async route => {
    const url = new URL(route.request().url());
    if (url.origin !== 'http://theme.test') return route.abort();
    const file = path.resolve(root, '.' + url.pathname);
    if (!file.startsWith(root)) return route.abort();
    await route.fulfill({path: file});
  });
  await page.goto('http://theme.test/docs/preview.html?main=Itachi&bubble=Itachi&width=' +
    (width === 860 ? 'auto' : width) + '#short');
  await page.waitForFunction(() => document.querySelector('.crow-wing') &&
    getComputedStyle(document.querySelector('.crow-wing')).backgroundImage.includes('rig.webp'));
  await page.locator('textarea').evaluate(el => el.scrollIntoView({block:'center'}));
  return page;
}

function geometry() {
  const rect = selector => document.querySelector(selector).getBoundingClientRect();
  const hit = document.querySelector('.ag-cs-crab-hit');
  const pills = [...document.querySelectorAll('.toolbar select')];
  const targets = [hit, ...pills];
  const clear = targets.every(target => {
    const {left, right, top, bottom} = target.getBoundingClientRect();
    return [[left+3,(top+bottom)/2],[(left+right)/2,top+3],[right-3,(top+bottom)/2]].every(([x,y]) =>
      document.elementFromPoint(x,y) === target);
  });
  const crow = document.querySelector('.itachi-crow');
  const r = crow?.getBoundingClientRect();
  return {
    width: rect('.surface-composer').width, size: r?.width, clear,
    hitGap: r && hit.getBoundingClientRect().left - r.right,
    pillGap: r && r.left - Math.max(...pills.map(p => p.getBoundingClientRect().right)),
    crop: r && {x: Math.floor(r.x)-4, y: Math.floor(r.y)-4, w: Math.ceil(r.width)+8, h: Math.ceil(r.height)+8},
  };
}

async function state(page, value) {
  await page.evaluate(value => {
    document.querySelector('.ag-cs-crab').dataset.animation = value;
  }, value);
}

// Advance both timer deadlines and actual Chromium compositor frames, including frames
// between screenshots. Screenshot latency cannot alter the sampled pose.
async function compositor(page) {
  const cdp = await page.context().newCDPSession(page);
  const {virtualTimeTicksBase} = await cdp.send('Emulation.setVirtualTimePolicy', {policy:'pause'});
  let elapsed = 0;
  async function draw(screenshot) {
    const result = await cdp.send('HeadlessExperimental.beginFrame', {
      frameTimeTicks: virtualTimeTicksBase + elapsed,
      ...(screenshot && {screenshot:{format:'png'}}),
    });
    return result.screenshotData;
  }
  await draw(false);
  return async (duration, capture = false) => {
    let remaining = duration;
    while (remaining > 0) {
      const step = Math.min(remaining, 1000/60);
      const expired = new Promise(resolve => cdp.once('Emulation.virtualTimeBudgetExpired', resolve));
      await cdp.send('Emulation.setVirtualTimePolicy', {policy:'advance', budget:step});
      await expired;
      remaining -= step;
      elapsed += step;
      if (remaining < .001) remaining = 0;
      if (remaining || !capture) await draw(false);
    }
    if (capture) return draw(true);
  };
}

async function strip(page, frames, crop, title, labels, filename) {
  const png = await page.evaluate(async ({frames,crop,title,labels}) => {
    const canvas = document.createElement('canvas');
    const cell = Math.max(112, crop.w * 2 + 12);
    canvas.width = cell * frames.length;
    canvas.height = crop.h * 2 + 68;
    const g = canvas.getContext('2d');
    g.fillStyle='#1b181d'; g.fillRect(0,0,canvas.width,canvas.height);
    g.font='15px system-ui'; g.fillStyle='#f4f1ef'; g.fillText(title,8,22);
    for (let i=0;i<frames.length;i++) {
      const img = new Image(); img.src='data:image/png;base64,'+frames[i]; await img.decode();
      g.drawImage(img,crop.x,crop.y,crop.w,crop.h,i*cell+6,32,crop.w*2,crop.h*2);
      g.fillText(labels[i],i*cell+8,canvas.height-10);
    }
    return canvas.toDataURL().split(',')[1];
  }, {frames,crop,title,labels});
  await writeFile(path.join(out,filename),Buffer.from(png,'base64'));
}

async function film(page,width,kind) {
  const tick = await compositor(page);
  const {crop} = await page.evaluate(geometry);
  const typing = kind === 'typing';
  if (typing) {
    await state(page,'typing');
    await tick(760); // Downstroke start after a complete warm-up cycle.
  }
  const frames=[], labels=[], matrices=[];
  const dt = typing ? 75 : 100;
  for (let i=0;i<8;i++) {
    if (!typing && i === 2) await state(page,'thinking');
    if (!typing && i === 4) await state(page,'happy');
    frames.push(await tick(i ? dt : 0,true));
    labels.push(i*dt+' ms');
    matrices.push(await page.locator('.crow-wing').evaluate(el=>getComputedStyle(el).transform));
    const g = await page.evaluate(geometry);
    assert.ok(g.clear && g.hitGap>0 && g.pillGap>0, JSON.stringify(g));
  }
  assert.ok(new Set(matrices).size >= (typing ? 6 : 3), 'wing must move between targets');
  await strip(page,frames,crop,width+' px · '+(typing?'Typing · 600 ms cycle':'Idle → thinking → happy'),labels,width+'-'+kind+'.png');
}

async function filmBunshin(page, width) {
  const tick = await compositor(page);
  const {crop, size} = await page.evaluate(geometry);
  // Include the full flock above and on either side of its perch.
  crop.x -= Math.ceil(size * 1.6);
  crop.y -= Math.ceil(size * 1.5);
  crop.w += Math.ceil(size * 2.7);
  crop.h += Math.ceil(size * 1.6);
  await page.locator('.itachi-crow-hit').dispatchEvent('dblclick');
  const marks = [90, 490, 620, 1100, 1260, 1510];
  const frames = [];
  for (const [i, mark] of marks.entries()) {
    frames.push(await tick(mark - (marks[i - 1] || 0), true));
    assert.ok((await page.evaluate(geometry)).clear);
  }
  await strip(page, frames, crop, width + ' px · Karasu Bunshin', marks.map(t => t + ' ms'), width + '-karasu.png');
}

async function filmSusanoo(page, width) {
  const tick = await compositor(page);
  const {crop, size} = await page.evaluate(geometry);
  crop.x -= Math.ceil(size * 0.65);
  crop.y -= Math.ceil(size * 0.95);
  crop.w += Math.ceil(size * 1.25);
  crop.h += Math.ceil(size * 1.05);
  const hit = page.locator('.itachi-crow-hit');
  await hit.dispatchEvent('pointerdown', {button: 0});
  const marks = [300, 560, 950, 1450, 2150, 2750];
  const frames = [];
  for (const [i, mark] of marks.entries()) {
    frames.push(await tick(mark - (marks[i - 1] || 0), true));
    assert.ok((await page.evaluate(geometry)).clear);
    if (mark === 300) assert.equal(await page.locator('.itachi-charge').count(), 1);
    if (mark === 560) {
      assert.equal(await page.locator('.itachi-susanoo').count(), 1);
      await hit.dispatchEvent('pointerup', {button: 0});
      await hit.dispatchEvent('click');
      assert.equal(await page.locator('.itachi-mangekyo[data-active]').count(), 0);
    }
    if (mark >= 560 && mark <= 2150) assert.equal(await page.locator('.itachi-susanoo').count(), 1);
    if (mark === 2750) assert.equal(await page.locator('.itachi-susanoo').count(), 0);
  }
  await strip(page, frames, crop, width + ' px · Susanoo', marks.map(t => t + ' ms'), width + '-susanoo.png');
}

async function filmFlame(page, width) {
  const tick = await compositor(page);
  const flame = page.locator('.itachi-amaterasu');
  const r = await flame.boundingBox();
  const composer = page.locator('.surface-composer');
  const box = await composer.boundingBox();
  const rim = await composer.evaluate(el => {
    const css = getComputedStyle(el, '::before');
    return {width: parseFloat(css.width), height: parseFloat(css.height)};
  });
  const center = box.x + box.width / 2;
  const scale = Math.min(rim.width / 276, rim.height / 30);
  // Include the 1px stroke on the rim crows. All flame paint is clipped to r horizontally.
  assert.ok(r.x > center - 58.5 * scale && r.x + r.width < center + 79.5 * scale);
  assert.match(await flame.evaluate(el => getComputedStyle(el).clipPath), /^inset/);
  const crop = {x: Math.floor(center-140), y: Math.floor(r.y)-42, w: 280, h: Math.ceil(r.height)+62};
  await page.locator('.itachi-crow-hit').dispatchEvent('dblclick');
  const marks = [250, 600, 1050, 1550, 1850, 2100];
  const midBurn = [720, 840, 960];
  const images = new Map();
  const heights = [];
  const opacity = [];
  let previous = 0;
  for (const mark of [...marks, ...midBurn].sort((a,b) => a-b)) {
    images.set(mark, await tick(mark - previous, true));
    previous = mark;
    if (midBurn.includes(mark)) {
      const y = await flame.locator('.ash-surge .ash-wave').first().evaluate(el =>
        new DOMMatrix(getComputedStyle(el, '::before').transform).m42);
      heights.push(y);
    } else {
      opacity.push(await flame.evaluate(el => {
        const surge = el.querySelector('.ash-surge');
        return surge ? Number(getComputedStyle(surge).opacity) : 0;
      }));
    }
    assert.ok((await page.evaluate(geometry)).clear);
  }
  assert.ok(heights[0] > heights[1] && heights[1] > heights[2], 'Upward wave: '+heights);
  assert.ok(opacity.slice(0,3).every(value => value > .85), JSON.stringify(opacity));
  assert.ok(opacity[3] > opacity[4] && opacity[4] > 0 && opacity[5] === 0, JSON.stringify(opacity));
  assert.equal(await flame.locator('.ash-surge').count(), 0);
  for (const [label, times] of [['amaterasu', marks], ['mid-burn', midBurn]]) {
    await strip(page,times.map(t => images.get(t)),crop,width+' px · Amaterasu',
      times.map(t => t+' ms'),width+'-'+label+'.png');
  }
  await page.locator('textarea').evaluate(el => el.focus({preventScroll:true}));
  const focus = await tick(700,true);
  const height = () => flame.locator('.ash-base').evaluate(el => el.getBoundingClientRect().height);
  const focusHeight = await height();
  await state(page,'typing');
  const typing = await tick(700,true);
  assert.equal(await flame.getAttribute('data-flame'), 'stoke');
  assert.ok(await height() > focusHeight * 1.1);
  await strip(page,[focus,typing],crop,width+' px · Amaterasu',['Focus','Focus + typing'],width+'-stoke.png');
}

async function captureComposer(page, width, tag) {
  const r=await page.locator('.surface-composer').boundingBox();
  await page.screenshot({path:path.join(out,width+'-'+tag+'.png'),clip:{
    x:Math.floor(r.x),y:Math.floor(r.y)-62,width:Math.ceil(r.width),height:Math.ceil(r.height)+64,
  }});
}

async function contrast(page) {
  const image=(await page.screenshot()).toString('base64');
  return page.evaluate(async data=>{
    const img=new Image(); img.src='data:image/png;base64,'+data; await img.decode();
    const canvas=document.createElement('canvas');
    canvas.width=img.width; canvas.height=img.height;
    const ctx=canvas.getContext('2d'); ctx.drawImage(img,0,0);
    function luminance(rgb) {
      const linear=Array.from(rgb).slice(0,3).map(c=>{
        c/=255; return c<=.04045 ? c/12.92 : ((c+.055)/1.055)**2.4;
      });
      return linear[0]*.2126+linear[1]*.7152+linear[2]*.0722;
    }
    const ratio=(a,b)=>(Math.max(a,b)+.05)/(Math.min(a,b)+.05);
    const pixel=(x,y)=>luminance(ctx.getImageData(Math.floor(x),Math.floor(y),1,1).data);
    const pill=document.activeElement;
    const {x,y,width}=pill.getBoundingClientRect();
    const ink=luminance(getComputedStyle(pill).color.match(/[\d.]+/g).map(Number));
    return {pillText:ratio(ink,pixel(x+width/2,y+3)),
      focusOutline:ratio(pixel(x+width/2,y-3),pixel(x+width/2,y-5))};
  },image);
}

async function checks(page,width) {
  const g = await page.evaluate(geometry);
  assert.equal(g.width,width);
  assert.equal(g.size,width===860?76:60);
  const hit = page.locator('.itachi-crow-hit');
  const burst = page.locator('.itachi-bunshin');
  await hit.hover();
  await page.waitForTimeout(140);
  assert.ok(await page.locator('.crow-eye').evaluate(el => Number(getComputedStyle(el).opacity) > .5));
  await hit.dblclick();
  // Force an idle blink during the burst and allow its opacity transition to settle.
  await page.locator('.itachi-crow').evaluate(el => { el.dataset.blink = '1'; });
  await page.waitForTimeout(270);
  assert.equal(await page.locator('.crow-lid').evaluate(el => getComputedStyle(el).opacity), '0');
  await page.locator('.itachi-crow').evaluate(el => { delete el.dataset.blink; });
  assert.equal(await burst.count(), 1);
  const strokes = () => page.locator('.bunshin-clone .crow-wing').evaluateAll(nodes =>
    nodes.map(el => getComputedStyle(el).transform));
  const beforeStroke = await strokes();
  assert.equal(beforeStroke.length, 5);
  await page.waitForTimeout(65);
  (await strokes()).forEach((matrix, i) => assert.notEqual(matrix, beforeStroke[i]));
  assert.equal(await page.locator('.surface-composer').getAttribute('data-bunshin'), '1');
  assert.ok((await page.evaluate(geometry)).clear);
  assert.ok(await page.locator('.itachi-crow').evaluate(el => Number(getComputedStyle(el).opacity) < .65));
  await captureComposer(page,width,'bunshin');
  await burst.waitFor({state:'detached'});

  // Long-press Susanoo Easter Egg: charge -> manifest -> suppress trailing click -> finish.
  const hitBox = await hit.boundingBox();
  const hx = hitBox.x + hitBox.width / 2;
  const hy = hitBox.y + hitBox.height / 2;
  const susanoo = page.locator('.itachi-susanoo');
  await page.mouse.move(hx, hy);
  await page.mouse.down();
  await page.waitForTimeout(210);
  assert.equal(await page.locator('.itachi-crow').getAttribute('data-charge'), '1');
  assert.equal(await page.locator('.itachi-charge').count(), 1);
  await page.waitForTimeout(320);
  assert.equal(await susanoo.count(), 1);
  assert.equal(await page.locator('.surface-composer').getAttribute('data-susanoo'), '1');
  assert.ok((await page.evaluate(geometry)).clear);
  await page.mouse.up();
  await page.waitForTimeout(60);
  assert.equal(await page.locator('.itachi-mangekyo[data-active]').count(), 0);
  assert.equal(await susanoo.count(), 1);
  await susanoo.waitFor({state:'detached'});
  await page.mouse.move(0, 0);
  await state(page,'typing');
  await page.waitForTimeout(280);
  const interruption = await page.evaluate(async () => {
    const wing=document.querySelector('.crow-wing');
    const matrix=()=>Array.from(new DOMMatrix(getComputedStyle(wing).transform).toFloat64Array());
    const before=matrix();
    wing.parentElement.parentElement.dataset.animation='drag';
    await Promise.resolve();
    return Math.max(...before.map((v,i)=>Math.abs(v-matrix()[i])));
  });
  assert.ok(interruption<.01,'mid-stroke snap: '+interruption);
  await captureComposer(page,width,'interrupt-drag');
  await state(page,'thinking');
  await hit.dblclick();
  await state(page,'error');
  assert.equal(await page.locator('.itachi-amaterasu').getAttribute('data-flame'), 'flare');
  await page.emulateMedia({reducedMotion:'reduce'});
  await burst.waitFor({state:'detached'});
  assert.equal(await page.locator('[data-bunshin]').count(), 0);
  assert.equal(await page.locator('.itachi-amaterasu').getAttribute('data-flame'), 'flare');
  await hit.dblclick();
  assert.equal(await burst.count(), 0);
  await page.emulateMedia({reducedMotion:'no-preference'});
  await hit.dispatchEvent('pointerdown', {button: 0});
  await page.waitForTimeout(520);
  assert.equal(await susanoo.count(), 1);
  await page.emulateMedia({reducedMotion:'reduce'});
  await susanoo.waitFor({state:'detached'});
  assert.equal(await page.locator('[data-susanoo],[data-charge]').count(), 0);
  await hit.dispatchEvent('pointerdown', {button: 0});
  await page.waitForTimeout(500);
  assert.equal(await susanoo.count(), 0);
  await hit.dispatchEvent('pointerup', {button: 0});
  for (const name of await page.locator('[name=mascot] option').evaluateAll(nodes=>nodes.map(n=>n.value))) {
    await state(page,name);
    const pose=await page.locator('.itachi-crow').evaluate(el=>[el.dataset.pose,el.dataset.beat,el.getAnimations({subtree:true}).length]);
    assert.deepEqual(pose,[name,undefined,0]);
    assert.equal(await page.locator('.ash-surge').count(), 0);
    assert.equal(await page.locator('.itachi-amaterasu').evaluate(el => el.getAnimations({subtree:true}).length), 0);
  }
  await state(page,'sleeping');
  await captureComposer(page,width,'reduced-sleep');
  await page.emulateMedia({reducedMotion:'no-preference'});
  const editor=page.locator('textarea');
  await editor.focus(); await page.waitForTimeout(1750);
  const rim=()=>page.locator('.surface-composer').evaluate(el=>getComputedStyle(el,'::after').transform);
  const lock=await rim(); assert.ok(lock.startsWith('matrix(1, 0, 0, 1,') || lock.startsWith('matrix(1, -'));
  await editor.pressSequentially('focus'); assert.equal(await rim(),lock);
  await page.keyboard.press('Shift+Tab');
  assert.ok(await page.evaluate(()=>document.activeElement.matches('.toolbar select:focus-visible') &&
    parseFloat(getComputedStyle(document.activeElement).outlineWidth)>=2));
  const contrasts=await contrast(page);
  assert.ok(contrasts.pillText>=4.5 && contrasts.focusOutline>=3,JSON.stringify(contrasts));
  for (const [main,bubble,minimal] of [['1-Liz','Itachi',false],['Itachi','1-Liz',false],['Itachi','Itachi',true]]) {
    await page.selectOption('[name=main]',main); await page.selectOption('[name=bubble]',bubble);
    await page.locator('[name=minimal]').setChecked(minimal);
    assert.equal(await page.locator('.itachi-crow').count(),Number(!minimal && bubble==='Itachi'));
    assert.ok((await page.evaluate(geometry)).clear,width+'px '+main+'/'+bubble+' hit test');
    await captureComposer(page,width,minimal?'Minimal':main+'-'+bubble);
  }
  await page.locator('[name=minimal]').uncheck();
  await page.evaluate(()=>{
    const host=document.querySelector('.ag-cs-crab');
    const clone=host.cloneNode(false); host.replaceWith(clone);
  });
  await page.waitForFunction(()=>document.querySelectorAll('.ag-cs-crab > .itachi-crow').length===1);
  return {contrast:contrasts,size:g.size,hitGap:g.hitGap,pillGap:g.pillGap,interruptionMatrixDelta:interruption};
}

async function trace(browser,width,kind) {
  const page=await preview(browser,width);
  if (kind === 'typing') await state(page,'typing');
  await page.waitForTimeout(720);
  const cdp=await page.context().newCDPSession(page);
  const events=[];
  cdp.on('Tracing.dataCollected',({value})=>events.push(...value));
  await cdp.send('Tracing.start',{categories:'devtools.timeline,cc,benchmark',transferMode:'ReportEvents'});
  const times=await page.evaluate(kind=>new Promise(resolve=>{
    const values=[];
    let released = false;
    function frame(t) {
      if (kind === 'bunshin' && values.length === 1) {
        document.querySelector('.itachi-crow-hit').dispatchEvent(new MouseEvent('dblclick'));
      }
      if (kind === 'susanoo' && values.length === 1) {
        document.querySelector('.itachi-crow-hit').dispatchEvent(new PointerEvent('pointerdown', {button: 0}));
      }
      if (kind === 'susanoo' && !released && values.length > 1 && t - values[1] > 520) {
        released = true;
        document.querySelector('.itachi-crow-hit').dispatchEvent(new PointerEvent('pointerup', {button: 0}));
      }
      values.push(t);
      const sampling = kind === 'bunshin'
        ? values.length < 2 || t - values[1] < 2050
        : kind === 'susanoo'
          ? values.length < 2 || t - values[1] < 2750
          : values.length < 181;
      if (sampling) requestAnimationFrame(frame);
      else resolve(values);
    }
    requestAnimationFrame(frame);
  }),kind);
  const done=new Promise(resolve=>cdp.once('Tracing.tracingComplete',resolve));
  await cdp.send('Tracing.end'); await done;
  await writeFile(path.join(out,width+'-'+kind+'-trace.json'),JSON.stringify({traceEvents:events}));
  const delta=times.slice(1).map((t,i)=>t-times[i]).sort((a,b)=>a-b);
  const draws=events.filter(e=>e.name==='DirectRenderer::DrawFrame' && e.ph==='X');
  const drawTimes=draws.map(e=>e.dur/1000).sort((a,b)=>a-b);
  const reports=events.filter(e=>e.name==='PipelineReporter' && e.ph==='b' &&
    e.args.frame_reporter?.has_compositor_animation);
  await page.close();
  return {samples:delta.length,medianMs:delta[Math.floor(delta.length * .5)],p95Ms:delta[Math.floor(delta.length * .95)],maxMs:delta.at(-1),
    over16_7ms:delta.filter(ms=>ms>16.701).length,over25ms:delta.filter(ms=>ms>25).length,
    drawFrames:draws.length,drawP95Ms:drawTimes[Math.floor(drawTimes.length*.95)],
    animatedFramesReported:reports.length,animatedFramesDropped:reports.filter(e=>e.args.frame_reporter.state==='STATE_DROPPED').length};
}

try {
  for (const width of [860,540,320]) {
    for (const kind of ['typing','sequence','bunshin','susanoo','flame']) {
      const page=await preview(browser,width);
      if (kind === 'bunshin') await filmBunshin(page,width);
      else if (kind === 'susanoo') await filmSusanoo(page,width);
      else if (kind === 'flame') await filmFlame(page,width);
      else await film(page,width,kind);
      await page.close();
    }
  }
} finally { await browser.close(); }
const realtime=await chromium.launch(launch);
try {
  for (const width of [860,540,320]) {
    const page=await preview(realtime,width);
    report.widths[width]=await checks(page,width);
    await page.close();
  }
  report.chromium=realtime.version();
  for (const width of [860,540,320]) {
    report.widths[width].trace=await trace(realtime,width,'typing');
    report.widths[width].bunshin=await trace(realtime,width,'bunshin');
    report.widths[width].susanoo=await trace(realtime,width,'susanoo');
  }
  await writeFile(path.join(out,'results.json'),JSON.stringify(report,null,2));
  for (const [width, {bunshin, susanoo}] of Object.entries(report.widths)) {
    assert.ok(bunshin.animatedFramesReported > 0 && bunshin.drawP95Ms < 1000/60, JSON.stringify(bunshin));
    assert.equal(bunshin.animatedFramesDropped, 0, width + 'px Bunshin trace');
    assert.ok(susanoo.animatedFramesReported > 0 && susanoo.drawP95Ms < 1000/60, JSON.stringify(susanoo));
    assert.equal(susanoo.animatedFramesDropped, 0, width + 'px Susanoo trace');
  }
  console.log(out,report);
} finally { await realtime.close(); }
