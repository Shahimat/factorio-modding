import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createHash} from 'node:crypto';
import {closeSync, existsSync, openSync, readFileSync} from 'node:fs';
import type {Point} from '../../../../packages/ui-test-engine/src/profiles.ts';
import type {Bounds, Raster} from '../../../../packages/ui-test-engine/src/visual.ts';
import {blockingClock} from '../../../../packages/ui-test-engine/src/x-steps.ts';

export type Kind = 'assignment' | 'group';
type Rgb = readonly [number, number, number];
const COLORS = {
  assignment: {a: [0,255,255], b: [255,0,255]},
  group: {a: [49,136,255], b: [69,255,131]},
} as const;

function ink(image: Raster, area: Bounds, rgb: Rgb, button = false): Bounds {
  let left = image.width, top = image.height, right = -1, bottom = -1, count = 0;
  const palettes = button ? [rgb,rgb.map(channel=>Math.floor(channel*0.3))] : [rgb];
  for (let y = Math.max(0,area.y); y < Math.min(image.height,area.y+area.height); y++) {
    for (let x = Math.max(0,area.x); x < Math.min(image.width,area.x+area.width); x++) {
      const i = (y*image.width+x)*4;
      if (!palettes.some(color=>color.every((channel,k)=>Math.abs((image.data[i+k] ?? 0)-channel)<=7))) continue;
      count++;
      left = Math.min(left,x); right = Math.max(right,x); top = Math.min(top,y); bottom = Math.max(bottom,y);
    }
  }
  assert(count >= 8 && bottom-top < 40, `Missing or duplicated title ${rgb} in ${JSON.stringify(area)}: ${count} pixels at y=${top}..${bottom}`);
  return {x:left, y:top, width:right-left+1, height:bottom-top+1};
}

export function titles(image: Raster, area: Bounds, kind: Kind) {
  return {a:ink(image,area,COLORS[kind].a,kind==='assignment'), b:ink(image,area,COLORS[kind].b,kind==='assignment')};
}

export function nextGroup(image: Raster, area: Bounds) { return ink(image,area,[255,113,67]); }

/** Search the rendered ridges after this title, then let the native input event identify the actual target. */
export function grip(image: Raster, name: Bounds, area: Bounds): Point {
  const y = name.y + Math.floor(name.height/2);
  let start = 0, flips = 0, last = 0;
  for (let x = name.x+name.width; x < Math.min(image.width,area.x+area.width); x++) {
    const i = (y*image.width+x)*4;
    const r = image.data[i] ?? 0, g = image.data[i+1] ?? 0, b = image.data[i+2] ?? 0;
    if (r >= 37 && r <= 56 && Math.abs(r-g)<=2 && Math.abs(r-b)<=2) {
      const shade = r >= 47 ? 2 : 1;
      if (!start) start = x;
      if (last && last !== shade) flips++;
      last = shade;
    } else {
      if (start && x-start >= 12 && flips >= 4) return {x:Math.floor((start+x-1)/2), y};
      start = 0; flips = 0; last = 0;
    }
  }
  throw new Error(`Missing visible grip after ${JSON.stringify(name)} at y=${y}`);
}

/** Compare translated native content including its detail, not just its filled background. */
export function comparePatch(before: Raster, after: Raster, box: Bounds, dx: number, dy: number) {
  let different = 0;
  const colors = new Set<number>();
  const x = box.x+dx, y = box.y+dy;
  assert(x >= 0 && y >= 0 && x+box.width <= after.width && y+box.height <= after.height, 'Patch outside the capture');
  for (let row = 0; row < box.height; row++) for (let col = 0; col < box.width; col++) {
    const i = ((box.y+row)*before.width+box.x+col)*4, j = ((y+row)*after.width+x+col)*4;
    const r = before.data[i] ?? 0, g = before.data[i+1] ?? 0, b = before.data[i+2] ?? 0;
    colors.add((r<<16)|(g<<8)|b);
    if (Math.abs(r-(after.data[j] ?? 0)) > 8 || Math.abs(g-(after.data[j+1] ?? 0)) > 8
      || Math.abs(b-(after.data[j+2] ?? 0)) > 8) different++;
  }
  return {colors:colors.size, match:1-different/(box.width*box.height), box, dx, dy};
}

/** Continuously sample the title on the private X display, including the instant the native root is hidden. */
export function watchCorner(file: string, window: string, env: NodeJS.ProcessEnv, original: Raster, box: Bounds) {
  const bytes = Buffer.alloc(box.width*box.height*3);
  for (let row=0; row<box.height; row++) for (let col=0; col<box.width; col++) {
    const i=((box.y+row)*original.width+box.x+col)*4;
    bytes.set(original.data.subarray(i,i+3),(row*box.width+col)*3);
  }
  const reference = createHash('sha256').update(bytes).digest('hex');
  const err = openSync(file+'.log','w');
  const ffmpeg = spawn('ffmpeg',['-nostdin','-v','error','-f','x11grab','-window_id',window,'-draw_mouse','0','-framerate','120',
    '-video_size',`${box.width}x${box.height}`,'-probesize','32','-analyzeduration','0','-i',`${env['DISPLAY']}+${box.x},${box.y}`,
    '-pix_fmt','rgb24','-c:v','rawvideo','-threads','1','-f','framehash','-hash','sha256','-flush_packets','1',file],{env,stdio:['ignore','ignore',err]});
  closeSync(err);
  const hashes = () => existsSync(file) ? [...readFileSync(file,'utf8').matchAll(/,\s*([a-f0-9]{64})\s*$/gm)].map(m=>m[1]) : [];
  const clock = blockingClock(), deadline = clock.now()+5000;
  try {
    while (hashes().length<3 && clock.now()<deadline) clock.sleep(15);
    assert(hashes().includes(reference),`X title sampler did not see the same pixels as the PNG: ${file}`);
  } catch (error) {
    ffmpeg.kill('SIGINT');
    throw error;
  }
  return {
    sampleCount: () => hashes().length,
    finish() {
      ffmpeg.kill('SIGINT');
      const observed = hashes();
      return {box,samples:observed.length,different:observed.filter(hash=>hash!==reference).length};
    },
  };
}
