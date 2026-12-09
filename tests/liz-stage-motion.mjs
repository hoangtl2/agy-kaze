// Standalone: node tests/liz-stage-motion.mjs [capture-directory]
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
const out = process.argv[2] || await mkdtemp(path.join(tmpdir(), 'liz-stage-'));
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
  await page.goto('http://theme.test/docs/preview.html?main=1-Liz&bubble=1-Liz&width=' +
    (width === 860 ? 'auto' : width) + '#short');
  await page.waitForFunction(() => document.querySelector('.liz-body') &&
    getComputedStyle(document.querySelector('.liz-body')).backgroundImage.includes('mascot.webp'), undefined, {polling:50});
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
  const cat = document.querySelector('.liz-cat-hit');
  const r = cat?.getBoundingClientRect();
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

async function film(page, width) {
  const tick = await compositor(page);
  const {crop} = await page.evaluate(geometry);
  const poses = ['idle','blink','sleeping','thinking','happy','error'];
  const portraits = [];
  const cat = page.locator('.liz-cat');
  for (const pose of poses) {
    if (pose === 'blink') {
      // Sample the closed point deterministically without waiting for random idle timing.
      await cat.evaluate(el => { el.dataset.blink = '1'; });
    } else await state(page, pose);
    portraits.push(await tick(pose === 'blink' ? 90 : 360, true));
    const opacity = await page.locator('.liz-lids').evaluate(el => getComputedStyle(el).opacity);
    assert.equal(opacity, ['blink','sleeping'].includes(pose) ? '1' : '0');
  }
  await strip(page, portraits, {x:crop.x-12,y:crop.y-16,w:crop.w+24,h:crop.h+20},
    width+' px · Poses', poses, width+'-poses.png');
  crop.x -= 115;
  crop.y -= 125;
  crop.w += 220;
  crop.h += 144;
  const hit = page.locator('.liz-cat-hit');
  for (const [kind, marks] of Object.entries({
    typing:[50,160,260,420,590], glint:[60,210,480,820,1150],
    encore:[140,380,740,1120,1540], finale:[250,620,1050,1700,2150,2450,2700]
  })) {
    await state(page, kind === 'typing' ? 'typing' : 'idle');
    if (kind === 'glint') await hit.dispatchEvent('click');
    if (kind === 'encore') await hit.dispatchEvent('dblclick');
    if (kind === 'finale') await hit.dispatchEvent('pointerdown', {button:0,isPrimary:true});
    const frames = [];
    for (const [i, mark] of marks.entries()) {
      frames.push(await tick(mark - (marks[i-1] || 0), true));
      const g = await page.evaluate(geometry);
      assert.ok(g.clear && g.hitGap > 0 && g.pillGap > 0, JSON.stringify(g));
      if (kind !== 'typing' && i === 2) assert.equal(await page.locator('.liz-'+kind).count(),1);
    }
    if (kind === 'finale') await hit.dispatchEvent('pointerup');
    await strip(page,frames,crop,width+' px · '+kind,marks.map(t=>t+' ms'),width+'-'+kind+'.png');
  }
}

async function checks(page, width) {
  const {width:actual, size, clear, hitGap, pillGap} = await page.evaluate(geometry);
  assert.equal(actual,width);
  assert.ok(clear && hitGap > 0 && pillGap > 0);
  const hit = page.locator('.liz-cat-hit');
  const cat = page.locator('.liz-cat');
  const frame = page.locator('.surface-composer');
  await hit.hover();
  await page.waitForTimeout(220);
  assert.ok(await page.locator('.liz-jewel').evaluate(el => +getComputedStyle(el).opacity > .8));
  for (const [event, animation] of [['click','liz-bob'], ['dblclick','liz-wave']]) {
    const restarted = await hit.evaluate((el, {event, animation}) => {
      const trigger = () => {
        el.dispatchEvent(new MouseEvent(event));
        return el.closest('.surface-composer').getAnimations({subtree:true})
          .find(a => a.animationName === animation);
      };
      const first = trigger();
      const second = trigger();
      return !!first && !!second && first !== second;
    }, {event, animation});
    assert.ok(restarted, animation + ' should restart');
  }
  await hit.click();
  await page.locator('.liz-glint').waitFor();
  await hit.dblclick();
  assert.equal(await frame.getAttribute('data-encore'),'1');
  await page.mouse.down();
  await page.waitForTimeout(520);
  await page.mouse.up();
  assert.equal(await frame.getAttribute('data-finale'),'1');
  assert.equal(await page.locator('.liz-glint,.liz-encore').count(),0);
  await page.emulateMedia({reducedMotion:'reduce'});
  await page.waitForFunction(() => !document.querySelector('.liz-finale'));
  await hit.dblclick();
  await hit.click({delay:500});
  assert.equal(await page.locator('.liz-finale,.liz-charge,.liz-encore,.liz-glint,[data-effect],[data-finale],[data-encore]').count(),0);
  const poses = await page.locator('[name=mascot] option').evaluateAll(nodes => nodes.map(n=>n.value));
  assert.equal(poses.length,14);
  const matrices = new Set();
  for (const pose of poses) {
    await state(page,pose);
    assert.equal(await cat.getAttribute('data-pose'),pose);
    assert.equal(await page.locator('.liz-stage').getAttribute('data-stage'),
      ({typing:'tempo',thinking:'rehearse',error:'flare'})[pose] || 'off');
    assert.equal(await frame.evaluate(el=>el.getAnimations({subtree:true}).length),0);
    matrices.add(await cat.evaluate(el=>getComputedStyle(el).transform));
  }
  assert.equal(matrices.size,14);
  await page.emulateMedia({reducedMotion:'no-preference'});
  await state(page,'poke-left');
  await page.waitForTimeout(80);
  const interruption = await cat.evaluate(async el => {
    const matrix = () => new DOMMatrix(getComputedStyle(el).transform).toFloat64Array();
    const before = matrix();
    el.parentNode.dataset.animation = 'poke-right';
    await Promise.resolve();
    const after = matrix();
    return Math.max(...before.map((v,i)=>Math.abs(v-after[i])));
  });
  assert.ok(interruption < .05, String(interruption));
  await page.waitForTimeout(320);
  assert.ok(await cat.evaluate(el=>new DOMMatrix(getComputedStyle(el).transform).b < 0));
  await page.locator('textarea').fill('pulse');
  assert.ok(await frame.evaluate(el=>el.getAnimations({subtree:true}).some(a=>a.effect.pseudoElement==='::before')));
  await page.keyboard.press('Shift+Tab');
  assert.ok(await page.evaluate(()=>document.activeElement.matches('.toolbar select:focus-visible') &&
    parseFloat(getComputedStyle(document.activeElement).outlineWidth)>=2));
  const ratios = await contrast(page);
  assert.ok(ratios.pillText >= 4.5 && ratios.focusOutline >= 3, JSON.stringify(ratios));
  for (const [main,bubble] of [['1-Liz','Itachi'], ['Itachi','1-Liz']]) {
    await page.selectOption('[name=main]',main);
    await page.selectOption('[name=bubble]',bubble);
    assert.equal(await cat.count(), Number(bubble === '1-Liz'));
    assert.equal(await page.locator('.itachi-crow').count(), Number(bubble === 'Itachi'));
    assert.ok((await page.evaluate(geometry)).clear);
  }
  await hit.dispatchEvent('dblclick');
  await page.locator('.ag-cs-crab').evaluate(host => host.replaceWith(host.cloneNode(false)));
  await page.waitForFunction(() => document.querySelectorAll('.ag-cs-crab > .liz-cat').length === 1);
  assert.equal(await hit.count(),1);
  assert.equal(await page.locator('.liz-stage').count(),1);
  assert.equal(await frame.getAttribute('data-encore'),null);
  await hit.dispatchEvent('click');
  assert.equal(await page.locator('.liz-glint').count(),1);
  await page.locator('[name=minimal]').check();
  assert.equal(await page.locator('[class^="liz-"]').count(),0);
  return {size, clear, hitGap, pillGap, contrast:ratios, interruption};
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
    let released = false, seen = false;
    function frame(t) {
      if (kind === 'encore' && values.length === 1) {
        document.querySelector('.liz-cat-hit').dispatchEvent(new MouseEvent('dblclick'));
      }
      if (kind === 'finale' && values.length === 1) {
        document.querySelector('.liz-cat-hit').dispatchEvent(new PointerEvent('pointerdown', {button: 0, isPrimary:true}));
      }
      if (kind === 'finale' && !released && values.length > 1 && t - values[1] > 520) {
        released = true;
        document.querySelector('.liz-cat-hit').dispatchEvent(new PointerEvent('pointerup', {button: 0, isPrimary:true}));
      }
      seen ||= !!document.querySelector(kind === 'typing' ? '.liz-cat[data-pose=typing]' : '.liz-' + kind);
      values.push(t);
      const sampling = kind === 'encore'
        ? values.length < 2 || t - values[1] < 2050
        : kind === 'finale'
          ? values.length < 2 || t - values[1] < 2750
          : values.length < 181;
      if (sampling) requestAnimationFrame(frame);
      else resolve(seen ? values : []);
    }
    requestAnimationFrame(frame);
  }),kind);
  assert.ok(times.length, kind + ' must run during its trace');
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

const widths = [860,540,320];
try {
  for (const width of widths) {
    const page = await preview(browser,width);
    await film(page,width);
    await page.close();
  }
} finally { await browser.close(); }

const realtime = await chromium.launch(launch);
try {
  report.chromium = realtime.version();
  for (const width of widths) {
    const page = await preview(realtime,width);
    report.widths[width] = await checks(page,width);
    await page.close();
  }
  for (const width of widths) {
    for (const kind of ['typing','encore','finale']) {
      report.widths[width][kind] = await trace(realtime,width,kind);
    }
  }
  await writeFile(path.join(out,'results.json'),JSON.stringify(report,null,2));
  console.log(out, JSON.stringify(report,null,2));
  for (const result of Object.values(report.widths)) {
    for (const metrics of [result.typing,result.encore,result.finale]) {
      assert.ok(metrics.animatedFramesReported > 0 && metrics.drawP95Ms < 16.67, JSON.stringify(metrics));
      assert.equal(metrics.animatedFramesDropped,0,JSON.stringify(metrics));
    }
  }
} finally { await realtime.close(); }
