/** Ordinary, production editor. Run from the repository root with Node 24, optionally --scale=1 or --scale=1.5. */
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {appendFileSync, existsSync, readFileSync, writeFileSync} from 'node:fs';
import {copyFile, cp, mkdir, mkdtemp, writeFile} from 'node:fs/promises';
import {basename, join, relative, resolve} from 'node:path';
import {PNG} from 'pngjs';

import {completedCleanly, noComplaints} from '../../../../packages/ui-test-engine/src/journal.ts';
import {runProcess} from '../../../../packages/ui-test-engine/src/process.ts';
import {BUILTINS, type Point} from '../../../../packages/ui-test-engine/src/profiles.ts';
import {runConfigIniText} from '../../../../packages/ui-test-engine/src/run-config.ts';
import type {Bounds} from '../../../../packages/ui-test-engine/src/visual.ts';
import {blockingClock, captureWindow} from '../../../../packages/ui-test-engine/src/x-steps.ts';
import {findGameBinary, gameReadData} from '../../../../tools/lib/game-install.ts';
import {STEAM_APP_ID} from '../../../../tools/lib/ingame-config.ts';
import {copyLuaLibraries} from '../../../../tools/lib/lua-library.ts';
import {near, offset} from './grip-preview-visual.mts';
import {comparePatch, grip, nextGroup, titles, watchCorner, type Kind} from './reorder-pixels.mts';
import {withTestDisplay} from './save-load.mts';

const ROOT = resolve(import.meta.dirname, '../../../..');
const MOD = 'shm-orbital-logistics';
const DRIVER = 'shm-ui-test-engine';
const clock = blockingClock();

interface Sample {
  tick: number; scale: number; root: Point; root_id: number; width: number; height: number;
  visible: boolean; open: boolean; focused: boolean; armed: boolean; cursor_empty: boolean; configured: boolean;
  layers: string; visible_layers: string; calls: number; renders: number; assignments: string; groups: string; selected: number;
  assignment_moves: number; group_moves: number; writes: number; clears: number; presses: number;
  last_target: string; last_kind: string; last_id: number; last_point: Point; last_click: string; saved: boolean;
  bound_press: boolean; passive_point: Point; passive_visible: boolean; passive_selected: boolean; passive_slot: string;
  window_ticks: number; idle_calls: number; idle_renders: number;
  receiver: boolean; passive_children: number; hub: string;
  hover_name: string; hover_kind: string; hover_id: number; hover_events: number;
}

function record(v: unknown): v is Record<string,unknown> { return v !== null && typeof v === 'object'; }
function point(v: unknown): v is Point { return record(v) && typeof v['x'] === 'number' && typeof v['y'] === 'number'; }
function sample(v: unknown): v is Sample {
  return record(v) && point(v['root']) && point(v['last_point']) && point(v['passive_point'])
    && ['tick','scale','root_id','width','height','calls','renders','selected','presses','assignment_moves','group_moves',
      'writes','clears','last_id','window_ticks','idle_calls','idle_renders','passive_children','hover_id','hover_events'].every(k => typeof v[k] === 'number')
    && ['open','visible','focused','armed','cursor_empty','configured','saved','bound_press','passive_visible','passive_selected','receiver']
      .every(k => typeof v[k] === 'boolean')
    && ['layers','visible_layers','assignments','groups','last_target','last_kind','last_click','passive_slot','hub','hover_name','hover_kind']
      .every(k => typeof v[k] === 'string');
}

function center(b: Bounds): Point { return {x:b.x+Math.floor(b.width/2),y:b.y+Math.floor(b.height/2)}; }
function areaOf(s: Sample): Bounds {
  return {x:s.root.x,y:s.root.y,width:Math.round(s.width*s.scale),height:Math.round(s.height*s.scale)};
}

function drive(dir: string, runtime: string, env: NodeJS.ProcessEnv, scale: number, negative: boolean, calibration: boolean) {
  const x = (...args: string[]) => {
    if (args[0] && ['mousemove','mousedown','mouseup','click','key'].includes(args[0])) {
      appendFileSync(join(dir,'input.jsonl'),JSON.stringify({elapsedMs:Math.round(performance.now()),input:args})+'\n');
    }
    return execFileSync('xdotool',args,{env,encoding:'utf8',timeout:8000}).trim();
  };
  const window = x('search','--sync','--onlyvisible','--name','^Factorio(: Space Age)? 2\\.1\\.');
  assert.match(window,/^\d+$/);
  x('windowfocus','--sync',window);
  assert.equal(x('getwindowfocus'),window);
  const mouse = (p: Point) => ['mousemove','--window',window,String(p.x),String(p.y)];
  const physical = (held: boolean) => {
    const pointer = execFileSync('xinput',['query-state','Virtual core XTEST pointer'],{env,encoding:'utf8',timeout:3000,stdio:['ignore','pipe','pipe']});
    assert.match(pointer, new RegExp(`button\\[1\\]=${held ? 'down' : 'up'}\\b`), 'X Button1 state');
  };
  const sampleFile = join(runtime,'script-output/reorder-preview/sample.json');
  let latest: Sample | undefined;
  let step = 'startup';
  let held = false;
  const trace = (label: string, s: Sample) => {
    appendFileSync(join(dir,'trace.jsonl'),JSON.stringify({label,held,s})+'\n');
    return s;
  };
  const read = (label: string, accept: (s: Sample) => boolean): Sample => {
    step = label;
    const deadline = clock.now()+7000;
    do {
      try {
        const raw: unknown = JSON.parse(readFileSync(sampleFile,'utf8'));
        if (sample(raw)) latest = raw;
      } catch { /* The game replaces the passive sample every three ticks. */ }
      if (latest && accept(latest)) return trace(label,latest);
      clock.sleep(12);
    } while (clock.now()<deadline);
    throw new Error(`Missing ${label}; last passive sample: ${JSON.stringify(latest)}`);
  };
  const after = (label: string, s: Sample, ticks: number) => read(label,v => v.tick >= s.tick+ticks);
  const idle: {name: string; ticks: number; calls: number; renders: number}[] = [];
  function quiet(name: string, start: Sample) {
    const end = after(name,start,60);
    const row = {name,ticks:end.window_ticks,calls:end.idle_calls,renders:end.idle_renders};
    idle.push(row);
    assert(row.ticks === 60 && row.calls === 0 && row.renders === 0, `Unexpected work in ${name}: ${JSON.stringify(row)}`);
    return end;
  }
  const nextCount = (kind: Kind, s: Sample) => kind === 'assignment' ? s.assignment_moves : s.group_moves;
  function before(kind: Kind) {
    const s = read(`${kind}-interactive`,v => v.visible && v.open && v.focused && !v.armed && v.selected===2);
    assert(s.cursor_empty);
    const area = areaOf(s);
    const image = captureWindow(window,env);
    const marks = titles(image,area,kind);
    const source = grip(image,marks.b,area);
    return {s,area,image,marks,source,target: {x:source.x,y:center(marks.a).y}};
  }
  type Scene = ReturnType<typeof before>;
  function down(kind: Kind, scene: Scene) {
    x(...mouse(scene.source));
    const ready = after('pointer on source',scene.s,6);
    x('mousedown','1'); held = true;
    const s = read(`${kind}-native-press`,v => v.presses===ready.presses+1 && v.armed && !v.visible && !!v.visible_layers);
    assert.equal(s.last_kind,kind==='group'?'block':'assignment',`Actual native element ${s.last_target}`);
    assert.equal(s.last_id,kind==='assignment' ? 2 : 4);
    assert(s.bound_press && near(s.last_point,scene.source,0) && s.root_id===scene.s.root_id && s.cursor_empty);
    assert(s.passive_visible && s.receiver && near(s.passive_point,scene.s.root,0) && s.passive_selected);
    if (kind==='group') assert.equal(s.passive_slot,'item/steel-plate/uncommon/71');
    physical(true);
    return s;
  }
  function release(fast?: {drop?: Point; back?: Point}) {
    x(...(fast?.drop ? mouse(fast.drop) : []),'mouseup','1',...(fast?.back ? mouse(fast.back) : []));
    held = false;
  }
  function restored(label: string, scene: Scene, commits: readonly [number,number]) {
    const end = read(label,v => !v.armed && v.visible && v.open && v.focused && v.visible_layers==='' && v.tick>scene.s.tick);
    assert.equal(end.root_id,scene.s.root_id);
    assert(near(end.root,scene.s.root,0) && end.cursor_empty && end.selected===2 && !end.receiver && end.passive_children===0, label);
    assert.deepEqual([end.assignment_moves-scene.s.assignment_moves,end.group_moves-scene.s.group_moves],commits,label);
    assert.deepEqual([end.writes,end.clears],[scene.s.writes,scene.s.clears],`${label}: hub slot writes`);
    assert.equal(end.hub,scene.s.hub,`${label}: hub flags and real slots`);
    return end;
  }
  function sameOrder(s: Sample, old: Sample) {
    assert.deepEqual([s.assignments,s.groups,s.assignment_moves,s.group_moves],
      [old.assignments,old.groups,old.assignment_moves,old.group_moves],'Shared order or move calls changed prematurely');
    assert.equal(s.hub,old.hub,'Hub flags or slots changed during drag');
  }
  function nativeName(id: 1|2) {
    const s = read('ordinary click editor owner',v => v.visible && v.focused && v.open);
    const name = titles(captureWindow(window,env),areaOf(s),'assignment')[id===1?'a':'b'];
    x(...mouse(center(name)),'click','1');
    return read(`ordinary name click ${id}`,v => v.tick>s.tick && v.selected===id && v.last_click.endsWith(`_${id}`)
      && v.last_click.startsWith('shm_ol_assignment_name_') && v.visible && v.focused && v.open);
  }
  function rowEdge(kind: Kind) {
    const scene = before(kind), y = center(scene.marks.a).y;
    const targetKind = kind==='assignment' ? 'assignment' : 'block', id = kind==='assignment' ? 1 : 3;
    function hover(xPos: number) {
      const start = read('before native edge hover',()=>true);
      x(...mouse({x:xPos,y}));
      const at = after(`hover ${kind} A at (${xPos},${y})`,start,6);
      assert(!at.armed && at.visible && at.focused && at.presses===scene.s.presses);
      return {x:xPos,y,widget:at.hover_name,kind:at.hover_kind,id:at.hover_id,serial:at.hover_events,
        onRow:at.hover_kind===targetKind && at.hover_id===id};
    }
    physical(false);
    let left = grip(scene.image,scene.marks.a,scene.area).x, right = scene.area.x+scene.area.width+1;
    assert(hover(left).onRow && !hover(right).onRow,`Could not bracket the native ${kind} header`);
    while (right-left>1) {
      const middle = Math.floor((left+right)/2);
      if (hover(middle).onRow) left=middle; else right=middle;
    }
    const inside = hover(left), outside = hover(right), back = hover(left);
    assert(inside.onRow && outside.kind!==targetKind && back.onRow && inside.widget===back.widget
      && outside.serial>inside.serial && back.serial>outside.serial,'Two neighbouring pixels must produce a native leave and re-entry');
    const drops: {path: string; point: Point; before: string; after: string; assignmentMoves: number; groupMoves: number}[] = [];
    const finished = read(`${kind} native edge calibrated`,()=>true);
    const edge = {kind,inside,outside,reentry:back,pressesDuringCalibration:finished.presses-scene.s.presses,drops};
    assert.equal(edge.pressesDuringCalibration,0);
    writeFileSync(join(dir,`${kind}-edge.json`),JSON.stringify(edge,null,2)+'\n');
    writeFileSync(join(dir,`${kind}-edge.png`),PNG.sync.write(captureWindow(window,env)));
    console.log(`Native ${kind} A right edge at ${scale*100}%: (${left},${y}) ${inside.widget}; (${right},${y}) ${outside.widget || 'no hovered widget'}`);
    x(...mouse({x:2,y}));
    after('clear the calibration tooltip',finished,9);
    return edge;
  }
  const edges: ReturnType<typeof rowEdge>[] = [];
  function edgeDrops(kind: Kind, restoreDy: number) {
    const order = (s: Sample) => kind==='assignment' ? s.assignments : s.groups;
    const natural = kind==='assignment' ? '1,2,3' : '1,2,3,4,5,6,7,8';
    const moved = kind==='assignment' ? '2,1,3' : '1,2,4,3,5,6,7,8';
    const commit = kind==='assignment' ? [1,0] as const : [0,1] as const;
    const alreadyMoved = order(before(kind).s)===moved;
    const paths = alreadyMoved ? ['restore','outside','inside'] as const : ['outside','inside','restore'] as const;
    let edge: ReturnType<typeof rowEdge> | undefined;
    for (const path of paths) {
      if (path==='outside') {
        edge = rowEdge(kind);
        edges.push(edge);
      }
      const scene = before(kind);
      assert.equal(order(scene.s),path==='restore'?moved:natural);
      assert.equal(scene.marks.b.y<scene.marks.a.y,path==='restore',`Visible ${kind} order before ${path}`);
      // In B,A order the distance between their titles includes the lifted B's height.
      // Undo the original travel over A; B can be taller than two neighbouring half-rows.
      const drop = path==='restore' ? offset(scene.source,0,restoreDy) : edge?.[path];
      assert(drop);
      if (path!=='restore') assert.equal(scene.target.y,drop.y,'The calibrated header moved before its drop');
      down(kind,scene);
      x(...mouse(drop));
      const translated = offset(scene.s.root,drop.x-scene.source.x,drop.y-scene.source.y);
      const at = read(`${kind} ${path} physical destination while held`,v=>v.armed && near(v.root,translated,0));
      sameOrder(at,scene.s);
      physical(true);
      release(path==='outside' && edge?{back:edge.inside}:undefined);
      const end = restored(`${kind} ${path} edge mouse-up (${drop.x},${drop.y})`,scene,path==='outside'?[0,0]:commit);
      const quiet = after(`${kind} ${path} order after release`,end,12);
      assert.equal(order(quiet),path==='inside'?moved:natural);
      sameOrder(quiet,end);
      const displayed = titles(captureWindow(window,env),areaOf(quiet),kind);
      assert.equal(displayed.b.y<displayed.a.y,path==='inside',`Visible ${kind} order after ${path}`);
      assert.equal(quiet.last_click.includes('trash'),false,'The calibration or drop clicked the trash');
      if (edge && path!=='restore') {
        edge.drops.push({path,point:{x:drop.x,y:drop.y},before:order(scene.s),after:order(quiet),
          assignmentMoves:quiet.assignment_moves-scene.s.assignment_moves,groupMoves:quiet.group_moves-scene.s.group_moves});
        writeFileSync(join(dir,`${kind}-edge.json`),JSON.stringify(edge,null,2)+'\n');
      }
    }
  }
  const images: {name: string; held: boolean; tick: number; a: Point; b: Point; corner: number; content?: number; returnMatch?: number}[] = [];
  const visualFailures: string[] = [];
  const corners: {kind: Kind; samples: number; different: number; box: Bounds}[] = [];
  let film: ReturnType<typeof watchCorner> | undefined;
  function visual(kind: Kind) {
    const approaching = before(kind);
    x(...mouse(approaching.source));
    const pointed = read(`${kind}-pointer at P0 before baseline`,()=>true);
    after(`${kind}-P0 settled without a press`,pointed,18);
    const scene = before(kind), {s,area,source,target,marks} = scene;
    physical(false);
    const prefix = kind+'-';
    const stroke = target.y-source.y;
    const stride = kind === 'group' ? nextGroup(scene.image,area).y-marks.b.y : marks.b.y-marks.a.y;
    assert(stroke< -20*scale, `${kind}: B must be below A`);
    const corner: Bounds = {x:area.x+4,y:area.y+4,width:Math.round(115*scale),height:Math.round(24*scale)};
    const slot: Bounds = {x:marks.b.x-Math.round(22*scale),y:marks.b.y+Math.round(22*scale),
      width:Math.round(38*scale),height:Math.round(39*scale)};
    const listArea = {x:area.x+Math.round(10*scale),y:area.y+Math.round(42*scale),
      width:area.width-Math.round(30*scale),height:area.height-Math.round(60*scale)};
    let pressImage: PNG | undefined;
    writeFileSync(join(dir,prefix+'before.png'),PNG.sync.write(scene.image));
    const stationary = watchCorner(join(dir,prefix+'corner.framehash'),window,env,scene.image,corner);
    film = stationary;
    const press = down(kind,scene);
    function stop(name: string, dx: number, dy: number, wait: number, expectation: 'press'|'overlap'|'shift'|'return') {
      const p = offset(source,dx,dy);
      const initialFrames = stationary.sampleCount();
      if (name!=='press') x(...mouse(p));
      const s2 = read(prefix+name+' physics',v => v.armed && !v.visible && !!v.visible_layers
        && near(v.root,offset(s.root,dx,dy),2) && v.tick>=press.tick+3);
      const at = after(prefix+name+' settled',s2,wait);
      assert(at.armed && at.cursor_empty && !at.visible && at.selected===2);
      sameOrder(at,s);
      physical(true);
      const deadline = clock.now()+3500;
      let note = '';
      do {
        const image = captureWindow(window,env);
        writeFileSync(join(dir,prefix+name+'.png'),PNG.sync.write(image));
        try {
          const current = titles(image,area,kind);
          const base = images.find(row=>row.name===prefix+'press');
          const reference = base ?? marks;
          const a = current.a, b = current.b;
          const initialMismatch = expectation==='press' && (!near(a,marks.a,2) || !near(b,marks.b,2))
            ? `${prefix}press at P0: A moved (${a.x-marks.a.x},${a.y-marks.a.y}) px; B moved (${b.x-marks.b.x},${b.y-marks.b.y}) px; maximum 2`
            : undefined;
          if (expectation!=='press') {
            assert(near(b,offset(reference.b,dx,dy),1),`Source: ${JSON.stringify({b,reference:reference.b,dx,dy})}`);
          }
          if (expectation==='shift') {
            assert(a.y>b.y && near(a,offset(reference.a,0,stride),1),
              `A did not yield before mouse-up: y=${a.y}, expected ${reference.a.y+stride} (started at ${reference.a.y})`);
          } else if (expectation!=='press') {
            assert(near(a,reference.a,0),`A moved before crossing or did not return: ${JSON.stringify(current)}`);
            if (expectation==='overlap') assert(b.y>a.y && b.y<reference.b.y, 'No overlap with neighbour');
          }
          const fixed = comparePatch(scene.image,image,corner,0,0);
          assert(fixed.colors>16 && fixed.match>0.985, `Stationary corner: ${fixed.match}`);
          let body: ReturnType<typeof comparePatch> | undefined;
          if (kind==='group') {
            const template = pressImage ?? scene.image;
            const box = base ? {...slot,x:slot.x+base.b.x-marks.b.x,y:slot.y+base.b.y-marks.b.y} : slot;
            const bx = base ? dx : b.x-marks.b.x, by = base ? dy : b.y-marks.b.y;
            body = comparePatch(template,image,box,bx,by);
            if (scale!==1 && body.match<=0.90) {
              for (const n of [-1,1]) {
                const quantized = comparePatch(template,image,box,bx,by+n);
                if (quantized.match>body.match) body = quantized;
              }
            }
          }
          if (body) assert(body.colors>25 && body.match>0.90, `Item and quantity: ${JSON.stringify(body)}`);
          if (expectation==='press') pressImage = image;
          const returned = expectation==='return' && pressImage ? comparePatch(pressImage,image,listArea,0,0) : undefined;
          if (returned) assert(returned.match>0.998,`Returning to P0 left the viewport displaced (${returned.match})`);
          physical(true);
          const bracket = read(prefix+name+' after PNG',v=>v.tick>at.tick);
          assert(bracket.armed && bracket.passive_visible && !bracket.visible && bracket.root_id===s.root_id);
          assert(stationary.sampleCount()>initialFrames,'No independent X sample in this held interval');
          sameOrder(bracket,s);
          if (initialMismatch) visualFailures.push(initialMismatch);
          images.push({name:prefix+name,held:true,tick:bracket.tick,a,b,corner:fixed.match,
            ...(body?{content:body.match}:{}),...(returned?{returnMatch:returned.match}:{})});
          return;
        } catch (error) { note = String(error); }
        clock.sleep(25);
      } while (clock.now()<deadline);
      const problem = `${prefix}${name} PNG: ${note}`;
      if (expectation !== 'shift') throw new Error(problem);
      visualFailures.push(problem);
    }
    stop('press',0,0,6,'press');
    stop('during-1',Math.round(12*scale),Math.round(stroke*0.36),10,'overlap');
    stop('during-2',Math.round(32*scale),stroke,kind==='group'?80:10,'shift');
    stop('return',0,0,6,'return');
    x(...mouse(target));
    const at = read(prefix+'target before release',v=>v.armed && near(v.root,offset(s.root,0,stroke),2));
    sameOrder(at,s);
    release();
    const end = restored(prefix+'released without another click',scene,kind==='assignment'?[1,0]:[0,1]);
    const fixed = film.finish();
    film = undefined;
    corners.push({kind,...fixed});
    assert.equal(fixed.different,0,`The visible ${kind} window corner changed in ${fixed.different} of ${fixed.samples} X samples`);
    assert.equal(nextCount(kind,end),nextCount(kind,s)+1);
    assert.equal(end.assignments,kind==='assignment'?'2,1,3':s.assignments);
    assert.equal(end.groups,kind==='group'?'1,2,4,3,5,6,7,8':s.groups);
    physical(false);
    writeFileSync(join(dir,prefix+'after.png'),PNG.sync.write(captureWindow(window,env)));
    return {end,restoreDy:-stroke};
  }
  const key = (name: string) => x('key',name);
  const top = () => { const s = read('before scroll to top',()=>true); key('F5'); return after('top',s,12); };
  function groups() {
    const prev = read('before group scroll',()=>true);
    key('F6'); const s = after('group aligned',prev,12);
    const area = areaOf(s), initial = titles(captureWindow(window,env),area,'group');
    x(...mouse(center(initial.b)),'click','5');
    after('native wheel scroll',s,15);
    const actual = titles(captureWindow(window,env),area,'group');
    assert(actual.b.y<initial.b.y-2,`Native wheel did not scroll ${initial.b.y} -> ${actual.b.y}`);
    return initial.b.y-actual.b.y;
  }
  try {
    const initial = read('ordinary player',v=>v.scale===scale);
    const button = offset({x:0,y:0},20,20,scale);
    x(...mouse(button),'click','1');
    const opened = read('production overview opened normally',v=>v.configured && v.open && v.focused && v.visible && v.selected===2);
    assert.equal(opened.last_click,'shm_ol_overview_button');
    assert.equal(opened.assignments,'1,2,3');
    assert.equal(opened.groups,'1,2,3,4,5,6,7,8');
    assert(initial.presses<opened.presses);
    if (calibration) {
      edges.push(rowEdge('assignment'));
      const wheelPixels = groups();
      edges.push(rowEdge('group'));
      return {scale,wheelPixels,idle,images,corners,edges,visualFailures};
    }
    x(...mouse({x:2,y:350}));
    quiet('before first grip',after('settled editor',opened,12));
    if (negative) {
      const {end} = visual('assignment');
      return {scale, wheelPixels:0, idle, images, corners, edges, visualFailures, finalOrder:end.assignments, moves:end.assignment_moves};
    }
    const quick = before('assignment');
    x(...mouse(quick.source),'mousedown','1','mouseup','1');
    const clicked = read('one quick physical click',v=>v.presses>quick.s.presses);
    assert.equal(clicked.last_id,2); assert.equal(clicked.last_kind,'assignment');
    sameOrder(restored('quick click cleanup',quick,[0,0]),quick.s);
    for (const edge of ['left','right']) {
      const scene = before('assignment');
      down('assignment',scene);
      x(...mouse(scene.target));
      read('inside before outside drop',v=>v.armed && v.root.y<scene.s.root.y-5);
      const outside = {x:edge==='left'?scene.area.x-15:scene.area.x+scene.area.width+15,y:scene.target.y};
      release({drop:outside,back:scene.target});
      const end = after(`returned immediately from ${edge}`,restored(edge+' release',scene,[0,0]),12);
      sameOrder(end,scene.s);
      assert(!end.armed && end.visible && end.visible_layers==='');
    }
    const cancelled = read('after cancellations',()=>true);
    x(...mouse({x:2,y:350}));
    quiet('after outside cancellation',after('settled cancellation',cancelled,9));
    const esc = before('assignment');
    down('assignment',esc); x(...mouse(esc.target));
    read('active movement before Escape',v=>v.armed && v.root.y<esc.s.root.y-5);
    key('Escape');
    const ended = read('Escape removed interception',v=>!v.armed && v.visible_layers==='');
    sameOrder(ended,esc.s);
    release();
    if (!ended.visible) x(...mouse(button),'click','1');
    nativeName(1); nativeName(2);
    const assignment = visual('assignment');
    x(...mouse({x:2,y:350}));
    quiet('after accepted release',after('settled move',assignment.end,9));
    nativeName(1); nativeName(2);
    const fast = before('assignment');
    down('assignment',fast);
    release({drop:fast.target});
    const quickMove = restored('fast movement and mouse-up at the valid row',fast,[1,0]);
    assert.equal(quickMove.assignments,'1,2,3');
    edgeDrops('assignment',assignment.restoreDy);
    const wheelPixels = groups();
    const group = visual('group');
    edgeDrops('group',group.restoreDy);
    top(); nativeName(1); nativeName(2);
    const stale = before('assignment');
    key('F7'); down('assignment',stale); x(...mouse(stale.target));
    const removed = read('target removed by a separate edit during hold',v=>v.assignments==='2,3');
    assert.equal(removed.assignment_moves,stale.s.assignment_moves);
    const afterEdit = {...stale,s:{...stale.s,writes:removed.writes,clears:removed.clears,hub:removed.hub}};
    const cancelledWhileHeld = restored('stale target cancels before mouse-up',afterEdit,[0,0]);
    physical(true);
    assert.equal(cancelledWhileHeld.assignments,'2,3');
    x(...mouse(offset(stale.target,-25,19,scale)));
    const still = after('move the mouse after stale cancellation with LMB still down',cancelledWhileHeld,12);
    physical(true);
    assert(still.visible && still.open && still.focused && !still.armed && !still.receiver && still.visible_layers==='');
    assert(near(still.root,stale.s.root,0),'Moving the mouse dragged the restored editor after its target disappeared');
    sameOrder(still,cancelledWhileHeld);
    release();
    after('stale mouse-up without further input',still,9);
    const final = restored('stale target release',afterEdit,[0,0]);
    assert.equal(final.assignments,'2,3');
    if (scale===1) {
      groups();
      const scene = before('group');
      key('F8'); down('group',scene); x(...mouse(scene.target));
      const saved = read('autosave requested with LMB held',v=>v.armed && v.saved);
      sameOrder(saved,scene.s);
      const archive = join(runtime,'saves','_autosave-held-preview.zip');
      const deadline = clock.now()+12_000;
      while (!existsSync(archive) && clock.now()<deadline) clock.sleep(35);
      assert(existsSync(archive),'Held autosave ZIP not produced');
      execFileSync('unzip',['-tqq',archive],{timeout:10000});
      physical(true);
      const bracket = read('ZIP completed while dragging',v=>v.tick>saved.tick && v.armed && v.saved);
      sameOrder(bracket,scene.s);
    }
    return {scale, wheelPixels, idle, images, corners, edges, visualFailures, finalOrder:final.assignments, moves:final.assignment_moves};
  } catch (error) {
    try { writeFileSync(join(dir,'failed.png'),PNG.sync.write(captureWindow(window,env))); }
    catch (captureError) { console.error(`Failure frame unavailable: ${String(captureError)}`); }
    throw new Error(`${step}: ${String(error)}`);
  } finally {
    if (held) release();
    film?.finish();
  }
}

const keys = {press:'mouse-button-1',top:'F5',scroll:'F6',stale:'F7',save:'F8'};
const data = Object.entries(keys).map(([name,key]) =>
  `{type='custom-input',name='shm-test-reorder-${name}',key_sequence='${key}',action='lua',consuming='none'}`);
const binary = findGameBinary();
const version = execFileSync(binary,['--version'],{encoding:'utf8'}).split('\n')[0];
assert.match(version ?? '',/^Version: 2\.1\./);
const args = process.argv.slice(2);
const negative = args.includes('--negative');
const calibration = args.includes('--calibrate-edges');
const argument = args.find(arg=>arg.startsWith('--scale='));
assert(!(negative && calibration) && args.length===Number(negative)+Number(calibration)+Number(!!argument)
  && (!argument || argument==='--scale=1' || argument==='--scale=1.5'),
  'Usage: node reorder-preview.mts [--scale=1|--scale=1.5] [--negative|--calibrate-edges]');
const scales = argument ? [Number(argument.slice(8))] : negative ? [1] : [1,1.5];
const parent = join(ROOT,'.work','ui-test-engine');
await mkdir(parent,{recursive:true});
const output = await mkdtemp(join(parent,'run-reorder-preview-'));
const results = [];
console.log(`Artifacts: ${relative(ROOT,output)}`);
for (const scale of scales) {
  const dir = join(output,String(scale*100)), runtime = join(dir,'runtime'), mods = join(runtime,'mods');
  const driver = join(mods,DRIVER), model = join(mods,MOD), host = join(driver,'scenarios/host');
  const config = join(runtime,'config.ini');
  try {
    await mkdir(host,{recursive:true});
    await Promise.all([
      cp(join(ROOT,'mods',MOD),model,{recursive:true}),
      copyFile(join(ROOT,'packages/ui-test-engine/runtime/info.json'),join(driver,'info.json')),
      copyFile(join(import.meta.dirname,'reorder-preview-world.lua'),join(driver,'control.lua')),
      writeFile(join(driver,'data.lua'),`data:extend({${data.join(',')}})\n`),
      writeFile(join(driver,'run-options.lua'),`return {scale=${scale},parked=${scale===1?0:8},negative=${negative}}\n`),
      writeFile(join(host,'control.lua'),''),
      writeFile(join(mods,'mod-list.json'),JSON.stringify({mods:['base',...BUILTINS,MOD,DRIVER].map(name=>({name,enabled:true}))})),
      writeFile(config,runConfigIniText(gameReadData(binary),runtime,scale)),writeFile(join(runtime,'steam_appid.txt'),`${STEAM_APP_ID}\n`),
    ]);
    await copyLuaLibraries(ROOT,model,['gui-engine']);
    const args = ['--config',config,'--mod-directory',mods];
    let evidence: ReturnType<typeof drive> | undefined;
    let costs: string[] = [];
    await withTestDisplay(runtime,async env=>{
      const run = await runProcess({binary,cwd:runtime,env,timeoutMs:210000,noEventMs:90000,
        args:[...args,'--disable-audio','--window-size','1280x720','--load-scenario',DRIVER+'/host'],
        onLine(line,progress) {
          if (!line.endsWith('REORDER_ACCEPT ready')) return undefined;
          progress.activity(); evidence = drive(dir,runtime,env,scale,negative,calibration);
          return 'complete';
        }});
      await writeFile(join(dir,'ordinary.log'),run.log);
      assert(completedCleanly(run) && noComplaints(run), `${run.reason}: ${run.diagnostics.join('; ')}; see ${dir}/ordinary.log`);
      costs = run.log.split('\n').filter(line=>line.includes('REORDER_ACCEPT_COST ')).map(line=>line.slice(line.indexOf('REORDER_ACCEPT_COST ')));
    });
    assert(evidence);
    if (scale===1 && !negative && !calibration) {
      let verified = false;
      const reader = await runProcess({binary,cwd:runtime,timeoutMs:80000,args:[...args,'--test-save',
        join(runtime,'saves/_autosave-held-preview.zip'),'--test-arg','held-preview'],onLine(line) {
        if (line.endsWith('REORDER_ACCEPT cold verified')) verified = true;
        return undefined;
      }});
      await writeFile(join(dir,'cold.log'),reader.log);
      assert(verified && reader.reason==='exit' && reader.code===0 && noComplaints(reader),'The held save did not recover: see cold.log');
    }
    const passed = evidence.visualFailures.length===0;
    results.push({passed,parked:scale===1?0:8,coldLoad:scale===1 && !negative && !calibration,costs,...evidence});
    console.log(`${passed?'PASS':'FAIL'} ${scale*100}%: ${evidence.images.length} held frames, ${JSON.stringify(evidence.idle)}`);
    if (!passed) {
      console.error(evidence.visualFailures.join('\n'));
      process.exitCode = 1;
    }
  } catch (error) {
    results.push({scale,passed:false,reason:String(error)});
    console.error(`FAIL ${scale*100}%: ${String(error)}`);
    process.exitCode = 1;
  }
  await writeFile(join(output,'report.json'),JSON.stringify({runId:basename(output),version,negative,calibration,results},null,2)+'\n');
  if (process.exitCode) break;
}
