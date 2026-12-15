import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { PNG } from 'pngjs';
import type { Point } from '../../../../packages/ui-test-engine/src/profiles.ts';
import type { Bounds } from '../../../../packages/ui-test-engine/src/visual.ts';
import { blockingClock, captureWindow, runSteps } from '../../../../packages/ui-test-engine/src/x-steps.ts';
import { near, offset, titlePixels } from './grip-preview-visual.mts';

export async function prepareRelease(fixture: string, host: string, negative: boolean) {
  const control = [
    ...(negative ? [
      'local world = require("world")', 'local destination = world.preview_destination',
      'world.preview_destination = function(position, start) return destination(position, start, false) end',
    ] : []),
    'local r = require("release")', 'script.on_event(defines.events.on_player_created, r.create)',
    ...['native','button','fixed','sample'].map(mode => `script.on_event("shm-preview-${mode}", r.configure)`),
    'script.on_event("shm-preview-press", r.press)',
    ...['location_changed','click','hover','leave'].map(event =>
      `script.on_event(defines.events.on_gui_${event}, r.${event === 'location_changed' ? 'location' : event})`),
    'remote.add_interface("grip-observer", {read = r.observe})', '',
  ];
  await writeFile(join(fixture,'control.lua'), control.join('\n'));
  // Only the level has a periodic observer. No key or pointer event is needed to read the result.
  await writeFile(join(host,'control.lua'), 'script.on_nth_tick(2, function() remote.call("grip-observer", "read") end)\n');
}

interface Sample {
  tick: number; case_number: number; serial: number; mode: string; scale: number; end_tick: number; writes: number;
  locations: number; top_hovers: number; home: Point; frame: Point; modal: Point; last: Point; armed: boolean; ended: string;
  destination: string; hit: string; hit_row: string; presses: number; headers: {A: Bounds; B: Bounds};
  press_point?: Point; pointer?: Point; order: string; shown: boolean; floating: boolean; valid: boolean; empty_hand: boolean; tick_handler: boolean;
}
function object(v: unknown): v is Record<string, unknown> { return v !== null && typeof v === 'object'; }
function point(v: unknown): v is Point { return object(v) && typeof v['x'] === 'number' && typeof v['y'] === 'number'; }
function bounds(v: unknown): v is Bounds {
  return object(v) && point(v) && typeof v['width'] === 'number' && typeof v['height'] === 'number';
}
function isSample(v: unknown): v is Sample {
  return object(v) && ['tick','case_number','serial','scale','end_tick','writes','locations','top_hovers','presses'].every(k => typeof v[k] === 'number')
    && ['armed','shown','floating','valid','empty_hand','tick_handler'].every(k => typeof v[k] === 'boolean')
    && ['mode','ended','destination','hit','hit_row','order'].every(k => typeof v[k] === 'string')
    && ['home','last','frame','modal'].every(k => point(v[k])) && ['press_point','pointer'].every(k => v[k] === undefined || point(v[k]))
    && object(v['headers']) && bounds(v['headers']['A']) && bounds(v['headers']['B']);
}
const KEYS = {upper: 'F6', plain: 'F7', 'hit-control': 'F8', rows: 'F9'} as const;

function points(s: Sample, gripX: number) {
  const src = offset(s.home,gripX,16,s.scale), a = offset(src,92,-80,s.scale), rect = s.headers.A;
  return {
    source:src, A:a, far:offset(src,465,-25,s.scale), left:offset(src,-80,-80,s.scale),
    right:{x:rect.x + rect.width, y:a.y}, rightInside:{x:rect.x + rect.width - 1, y:a.y},
    above:{x:a.x, y:rect.y - 1}, below:{x:a.x, y:rect.y + rect.height}, split:offset(src,-18,-80,s.scale),
  };
}
type Mark = keyof ReturnType<typeof points>;
interface Route {
  path: string; hold: Mark; drop?: Mark; expected: 'A' | 'source' | 'outside';
  returnImmediately?: boolean; gripX?: number; pause?: number;
}

type Titles = ReturnType<typeof titlePixels>;
type FrameCheck = (pixels: Titles) => Record<string, boolean>;

export function driveRelease(output: string, runtime: string, env: NodeJS.ProcessEnv, scale: number) {
  const x = (...args: string[]) => execFileSync('xdotool', args, {env, timeout: 8000, encoding:'utf8'}).trim();
  const window = x('search','--sync','--onlyvisible','--name','^Factorio(: Space Age)? 2\\.1\\.25');
  assert.match(window, /^\d+$/);
  x('windowfocus','--sync',window);
  assert.equal(x('getwindowfocus'),window);
  const clock = blockingClock(), file = join(runtime,'script-output/grip-preview/passive.json');
  let number = 0, held = false;
  function read(accept: (s: Sample) => boolean, label: string) {
    const deadline = clock.now() + 12000;
    do {
      try {
        const v: unknown = JSON.parse(readFileSync(file,'utf8'));
        if (isSample(v) && accept(v)) return v;
      } catch { /* A sample may be in the middle of a write. */ }
      clock.sleep(8);
    } while (clock.now() < deadline);
    throw new Error(`Missing passive game sample: ${label}`);
  }
  const after = (s: Sample, ticks: number) => read(v => v.case_number === s.case_number && v.tick >= s.tick + ticks, `${s.mode} +${ticks}`);
  const mouse = (p: Point) => ['mousemove','--window',window,String(p.x),String(p.y)];
  function configure(mode: keyof typeof KEYS) {
    for (let attempt=0; attempt<3; attempt++) {
      x('key',KEYS[mode]);
      const s = read(v => v.case_number > number && v.mode === mode, mode);
      number = s.case_number;
      if (s.scale !== scale) continue;
      const settled = after(s, 15);
      try {
        const {A,B,modal} = titlePixels(captureWindow(window,env),settled);
        if (Math.abs((A.y - modal.y)/scale - 38) < 6 && Math.abs((B.y - A.y)/scale - 80) < 8) return settled;
      } catch {
        // The layout can still be applying the requested scale or scroll position.
      }
    }
    throw new Error(`Could not configure ${mode} at scale ${scale}`);
  }
  function shot(name: string, sample: Sample, check: FrameCheck) {
    let image: PNG | undefined;
    // Physics can advance several ticks before X renders the corresponding widget layout.
    runSteps([{name, expect:'the expected native titles', act() {}, verify() {
      image = captureWindow(window,env);
      return Object.values(check(titlePixels(image,sample))).every(Boolean);
    }}], clock);
    assert(image, `No X frame for ${name}`);
    writeFileSync(join(output,`${name}.png`),PNG.sync.write(image));
    const pixels = titlePixels(image,sample);
    return {pixels, checks:check(pixels), tick:after(sample,0).tick};
  }
  function verifyNativeTargets() {
    let s = configure('rows');
    const m = points(s,24), rect = s.headers.A;
    const probes: readonly [string,Point,string][] = [
      ['valid',m.A,'A'], ['source',m.source,'B'], ['outside-left',m.left,'outside'],
      ['left-inside',{x:rect.x,y:m.A.y},'A'], ['left-outside',{x:rect.x-1,y:m.A.y},'outside'],
      ['right-inside',m.rightInside,'A'], ['right-outside',m.right,'outside'],
      ['top-inside',{x:m.A.x,y:rect.y},'A'], ['top-outside',m.above,'outside'],
      ['bottom-inside',{x:m.A.x,y:rect.y+rect.height-1},'A'], ['bottom-outside',m.below,'outside'],
      ['same-delta-left-grab',points(s,10).split,'outside'], ['same-delta-right-grab',points(s,38).split,'A'],
    ];
    const checks = probes.map(([name,at,expected]) => {
      x(...mouse(at),'click','1');
      const observed = read(v => v.case_number === s.case_number && v.presses > s.presses, name);
      s = observed;
      return {name, at, expected, actual:s.hit_row, element:s.hit,
        passed:s.hit_row === expected && !!s.press_point && near(s.press_point,at,0)};
    });
    writeFileSync(join(output,'native-targets.json'),JSON.stringify({rect, checks},null,2)+'\n');
    return checks.every(c => c.passed) && m.left.x < s.modal.x && m.left.y === m.A.y;
  }
  function trial(mode: 'upper'|'plain', route: Route, images = false) {
    const setup = configure(mode), idleBefore = after(setup, 60);
    const marks = points(setup,route.gripX ?? 24), src = marks.source, during = marks[route.hold], final = marks[route.drop ?? route.hold];
    const rowPixels = setup.headers.B.y - setup.headers.A.y;
    const base = images ? shot('upper-before',idleBefore,p => ({
      sourceStartsInMiddle: p.B.y > p.A.y && Math.abs(p.B.y - p.A.y - rowPixels) < 8 * scale,
    })) : undefined;
    x(...mouse(src)); const ready = after(idleBefore, 8);
    x('mousedown','1'); held = true;
    const press = read(v => v.case_number === number && v.presses > ready.presses, 'grip press');
    const moving = route.hold !== 'source';
    const firstPoint = moving ? offset(src,55,-28,scale) : src;
    const frameAt = (cursor: Point) => offset(setup.home,cursor.x - src.x,cursor.y - src.y);
    const arrived = (s: Sample, to: Point) => read(v => v.case_number === number && v.locations > s.locations
      && near(v.frame,frameAt(to),3), `native frame at ${to.x},${to.y}`);
    if (moving) x(...mouse(firstPoint));
    const first = after(moving ? arrived(press,firstPoint) : press, 24);
    const d1 = base && shot('upper-during-1',first,p => ({
      floatingBOverlapsUnmovedA: near(p.B,offset(base.pixels.B,55,-28,scale),3) && near(p.A,base.pixels.A)
        && p.B.y > base.pixels.A.y && p.B.y < base.pixels.A.y + rowPixels
        && p.B.x > base.pixels.A.x && p.B.x < base.pixels.A.x + setup.headers.A.width,
    }));
    if (moving) x(...mouse(during));
    const settled = after(moving ? arrived(first,during) : first,route.pause ?? 105);
    const d2 = base && shot('upper-during-2',settled,p => ({
      floatingBReachesSecondPosition: near(p.B,offset(base.pixels.B,92,-80,scale),3),
      neighborMovedOneRowWhileHeld: near(p.A,offset(base.pixels.A,0,rowPixels),3),
    }));
    const beforeUp = read(v => v.case_number === number && v.tick >= settled.tick, 'pre-up');
    x(...(route.drop ? mouse(final) : []),'mouseup','1',...(route.returnImmediately ? mouse(marks.A) : []));
    held = false;
    const released = mode === 'upper' ? read(v => v.case_number === number && v.top_hovers > 0, 'release hover') : after(beforeUp,24);
    const idleAfter = after(released,65);
    const end = base && shot('upper-after',idleAfter,p => ({
      finalRowsShowBAC: near(p.B,base.pixels.A,3) && near(p.A,offset(base.pixels.A,0,rowPixels),3),
    }));
    const validAfter = route.expected === 'A';
    const correctMotion = near(first.frame,frameAt(firstPoint),3) && near(beforeUp.frame,frameAt(during),3);
    const cursorMatchesInput = !!press.press_point && near(press.press_point,src,0)
      && !!beforeUp.pointer && near(beforeUp.pointer,during,0) && !!released.pointer && near(released.pointer,final,0);
    const observations = [idleBefore, press, first, beforeUp, released, idleAfter];
    const elapsed = released.end_tick - beforeUp.tick;
    const passed = correctMotion && cursorMatchesInput && press.hit === 'native_grip' && press.armed && beforeUp.armed
      && beforeUp.top_hovers === 0 && beforeUp.writes === 0 && beforeUp.order === 'ABC'
      && released.ended === route.expected && near(released.last,frameAt(final),3) && released.writes === (validAfter ? 1 : 0)
      && released.order === (validAfter ? 'BAC' : 'ABC') && released.top_hovers === 1 && elapsed >= 0 && elapsed <= 16
      && idleAfter.writes === released.writes && idleAfter.locations === released.locations && idleAfter.top_hovers === 1
      && !idleAfter.armed && !idleAfter.shown && !idleAfter.floating
      && observations.every(s => s.valid && s.empty_hand && !s.tick_handler);
    const visual = base && d1 && d2 && end && {
      checks:{...base.checks, ...d1.checks, ...d2.checks, ...end.checks,
        modalStayedPut: [d1,d2,end].every(p => near(p.pixels.modal,base.pixels.modal)),
        uncommittedWhileHeld: [first,beforeUp].every(s => s.armed && s.order === 'ABC' && s.writes === 0),
        committedOnRelease: released.order === 'BAC' && released.writes === 1 && !released.floating},
      frames:{before:base,during1:d1,during2:d2,after:end}, rowPixels,
    };
    return {path:route.path, pause:route.pause ?? 105, passed, correctMotion, cursorMatchesInput,
      input:{src,during,final}, elapsedTicksFromLastHeldSample: elapsed, observations, visual};
  }
  try {
    const nativeTargets = verifyNativeTargets();
    const audit = configure('hit-control');
    x(...mouse(offset(audit.home,24,16,scale)),'click','1');
    const hit = read(v => v.case_number === audit.case_number && v.presses > audit.presses, 'receiver click');
    const valid: Route = {path:'valid', hold:'A', expected:'A'};
    const plain = trial('plain',valid);
    const visualTrial = trial('upper',valid,true);
    const routes: Route[] = [
      {path:'source',hold:'source',expected:'source'},
      {path:'outside',hold:'far',expected:'outside'}, {path:'immediate',hold:'far',returnImmediately:true,expected:'outside'},
      {path:'fast-outside',hold:'A',drop:'far',returnImmediately:true,expected:'outside'},
      {path:'fast-valid',hold:'far',drop:'A',expected:'A'},
      {path:'outside-left',hold:'left',expected:'outside'},
      {path:'fast-outside-left',hold:'A',drop:'left',returnImmediately:true,expected:'outside'},
      {path:'outside-right',hold:'right',expected:'outside',pause:20}, {path:'inside-right',hold:'rightInside',expected:'A',pause:20},
      {path:'above-target',hold:'above',expected:'outside',pause:20}, {path:'below-target',hold:'below',expected:'outside',pause:20},
      {path:'same-delta-left-grab',gripX:10,hold:'split',expected:'outside',pause:20},
      {path:'same-delta-right-grab',gripX:38,hold:'split',expected:'A',pause:20},
      {...valid,pause:147},
    ];
    const trials = [visualTrial,...routes.map(route => trial('upper',route))];
    const setup = configure('upper');
    x(...mouse(offset(setup.home,24,16,scale)));
    const beforeClick = after(setup,8);
    x('mousedown','1','mouseup','1');
    const afterClick = read(v => v.case_number === setup.case_number && v.presses > beforeClick.presses && v.top_hovers > 0, 'quick grip release');
    const quiet = after(afterClick,65);
    x('click','1');
    const followingClick = read(v => v.case_number === setup.case_number && v.presses > quiet.presses, 'following button click');
    const quickSourceClick = afterClick.hit === 'native_grip' && afterClick.ended === 'source' && afterClick.writes === 0
      && afterClick.top_hovers === 1 && !quiet.armed && !quiet.shown && !quiet.floating && followingClick.hit === 'button_grip'
      && followingClick.writes === 0 && followingClick.top_hovers === 1;
    writeFileSync(join(output,'release-trials.json'),JSON.stringify({plain,trials,quickClick:{beforeClick,afterClick,quiet,followingClick}},null,2)+'\n');
    assert(visualTrial.visual);
    const controls = {nativeHeaderBounds: nativeTargets, upperActuallyTookPress: hit.hit === 'release_receiver',
      plainNativeMovedButDidNotFinish: plain.correctMotion && plain.observations.at(-1)?.armed === true,
      reproducibleRelease: quickSourceClick && trials.every(t => t.passed), ...visualTrial.visual.checks};
    return {scale, controls, effects:{winner:Object.values(controls).every(Boolean) ? 'static-top-button' : null,
      visual:visualTrial.visual, quickSourceClick, trials:trials.map(t=>({path:t.path,pause:t.pause,passed:t.passed,
        press:t.input.src,drop:t.input.final,pointer:t.observations.at(-1)?.pointer,
        elapsed:t.elapsedTicksFromLastHeldSample,ended:t.observations.at(-1)?.ended,writes:t.observations.at(-1)?.writes}))}};
  } finally { if (held) x('mouseup','1'); }
}
