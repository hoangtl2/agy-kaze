import assert from 'node:assert/strict';
import {writeFile} from 'node:fs/promises';
import path from 'node:path';

export async function filmCues(page, prefix, {compositor, strip, state, geometry}) {
  const tick = await compositor(page);
  const editor = page.locator('textarea');
  const greeting = page.locator('[data-agy-greeting]');
  const composer = page.locator('.surface-composer');
  await tick(400);
  async function capture(kind, crop, marks) {
    const frames = [];
    for (const [i,mark] of marks.entries()) {
      frames.push(await tick(mark - (marks[i-1] || 0), true));
      const g = await page.evaluate(geometry);
      assert.ok(g.clear && g.hitGap > 0 && g.pillGap > 0, JSON.stringify(g));
      if (kind !== 'home') {
        const active = i < marks.length - 1;
        assert.equal(await page.locator('.'+prefix+'-'+kind).count(), Number(active));
        if (kind === 'send') assert.equal(await composer.getAttribute('data-send'), active ? '1' : null);
      }
    }
    await strip(page,frames,crop,'860 px · '+prefix+' · '+kind,marks.map(t=>t+' ms'),'860-'+kind+'.png');
  }
  await page.evaluate(() => { location.hash = 'home'; });
  await tick(16);
  const h = await greeting.boundingBox();
  assert.ok(h && await greeting.evaluate(el=>getComputedStyle(el,'::before').backgroundImage.includes('greeting.svg')));
  await capture('home',{x:h.x+h.width/2-215,y:h.y-8,w:430,h:h.height+16},[35,125,380]);
  await page.evaluate(() => { location.hash = 'short'; });
  await tick(300);
  const box = await composer.boundingBox();
  await editor.evaluate(el => {
    el.value = 'Xin chào';
    el.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  });
  assert.equal(await editor.inputValue(),'');
  await capture('send',{x:box.x-4,y:box.y-54,w:box.width+8,h:110},[60,155,310,480]);
  await state(page,'thinking');
  await tick(550);
  await state(page,'happy');
  if (prefix === 'itachi') {
    assert.equal(await page.locator('.crow-feather').evaluate(el=>getComputedStyle(el).animationName),'none');
  }
  const {crop} = await page.evaluate(geometry);
  await capture('done',{x:crop.x-65,y:crop.y-60,w:crop.w+110,h:crop.h+90},[60,220,450,730,1000]);
}

export async function checkCues(page, prefix, state, geometry) {
  const editor = page.locator('textarea');
  const send = page.locator('.preview-send');
  const g = await page.evaluate(geometry);
  assert.ok(g.clear && g.hitGap > 0 && g.pillGap > 0);
  assert.ok(await send.evaluate(el => {
    const box = el.getBoundingClientRect();
    return el.contains(document.elementFromPoint(box.x+box.width/2,box.y+box.height/2)) &&
      [...document.querySelectorAll('.ag-cs-crab-hit,.toolbar select,.liz-cat-hit,.itachi-crow-hit')]
        .every(other => other.getBoundingClientRect().bottom < box.top);
  }));
  await editor.fill('Gửi');
  await editor.press('Shift+Enter');
  await editor.dispatchEvent('keydown',{key:'Enter',isComposing:true});
  assert.ok((await editor.inputValue()).includes('Gửi'));
  assert.equal(await page.locator('[data-send]').count(),0);
  await editor.press('Enter');
  assert.equal(await editor.inputValue(),'');
  await page.locator('.'+prefix+'-send').waitFor();
  await page.locator('[data-send]').waitFor({state:'detached'});
  await state(page,'thinking');
  await editor.fill('Xong');
  await send.click();
  await state(page,'happy');
  assert.equal(await editor.inputValue(),'');
  assert.equal(await page.locator('.'+prefix+'-send,.'+prefix+'-done').count(),2);
  await page.emulateMedia({reducedMotion:'reduce'});
  await page.waitForFunction(()=>!document.querySelector('[data-send],.liz-done,.itachi-done'));
  for (const scene of ['home','short']) {
    await page.locator('[data-scene='+scene+']').click();
    await page.locator('[data-view='+scene+']').waitFor();
    assert.deepEqual(await page.locator('.agy-shell').evaluate(el=>el.getAnimations({subtree:true}).map(a=>[a.animationName,a.transitionProperty,a.effect.target.className,a.playState])),[]);
  }
  await page.emulateMedia({reducedMotion:'no-preference'});
  await state(page,'idle');
  await page.mouse.move(0,0);
  await editor.evaluate(el=>el.scrollIntoView({block:'center'}));
  await page.waitForTimeout(350);
}

export async function trace(browser,width,kind,preview,state,out,prefix) {
  const page=await preview(browser,width);
  if (kind === 'typing') await state(page,'typing');
  if (kind === 'done') await state(page,'thinking');
  await page.waitForTimeout(720);
  const cdp=await page.context().newCDPSession(page);
  const events=[];
  cdp.on('Tracing.dataCollected',({value})=>events.push(...value));
  await cdp.send('Tracing.start',{categories:'devtools.timeline,cc,benchmark',transferMode:'ReportEvents'});
  const times=await page.evaluate(({kind,prefix})=>new Promise(resolve=>{
    const values=[];
    const hit = document.querySelector('.liz-cat-hit,.itachi-crow-hit');
    const hold = kind === 'finale' || kind === 'susanoo';
    const duration = {send:600,done:1100,encore:2050,bunshin:2050,finale:2750,susanoo:2750}[kind];
    const selector = kind === 'typing' ? '[data-pose="typing"]' : '.'+prefix+'-'+kind;
    let released = false, seen = false;
    function frame(t) {
      if (values.length === 1) {
        if (kind === 'send') {
          document.querySelector('textarea').value = 'Gửi';
          document.querySelector('.preview-send').click();
        } else if (kind === 'done') document.querySelector('.ag-cs-crab').dataset.animation = 'happy';
        else if (hold) hit.dispatchEvent(new PointerEvent('pointerdown',{button:0,isPrimary:true}));
        else if (kind !== 'typing') hit.dispatchEvent(new MouseEvent('dblclick'));
      }
      if (hold && !released && t-values[1] > 520) {
        released = true;
        hit.dispatchEvent(new PointerEvent('pointerup',{button:0,isPrimary:true}));
      }
      seen ||= !!document.querySelector(selector);
      values.push(t);
      if (duration ? values.length < 2 || t-values[1] < duration : values.length < 181) requestAnimationFrame(frame);
      else resolve(seen ? values : []);
    }
    requestAnimationFrame(frame);
  }),{kind,prefix});
  const done=new Promise(resolve=>cdp.once('Tracing.tracingComplete',resolve));
  await cdp.send('Tracing.end'); await done;
  await writeFile(path.join(out,width+'-'+kind+'-trace.json'),JSON.stringify({traceEvents:events}));
  assert.ok(times.length, kind + " must run during its trace");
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

export function verifyTraces(report) {
  for (const [width,result] of Object.entries(report.widths)) {
    for (const [kind,metrics] of Object.entries(result)) {
      if (!metrics || typeof metrics !== 'object' || kind === 'contrast') continue;
      const label = width+' px '+kind+' '+JSON.stringify(metrics);
      assert.ok(metrics.animatedFramesReported > 0 && metrics.drawP95Ms < 16.67, label);
      assert.equal(metrics.animatedFramesDropped,0,label);
    }
  }
}
