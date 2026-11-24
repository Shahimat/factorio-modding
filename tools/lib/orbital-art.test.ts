import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import {
  blank,
  blendPixel,
  drawArc,
  drawArrowHead,
  kindDepot,
  kindReserve,
  kindTransport,
  KIND_SIZE,
  route,
  ROUTE_HEIGHT,
  ROUTE_WIDTH,
  scale,
  thumbnail,
  THUMBNAIL_SIZE,
  withinArc,
} from './orbital-art.ts';

function alphaAt(image: { width: number; data: Uint8Array }, x: number, y: number): number {
  return image.data[(y * image.width + x) * 4 + 3] ?? 0;
}

function solid(width: number, height: number): ReturnType<typeof blank> {
  return blank(width, height, [200, 100, 50, 255]);
}

describe('orbital-art', () => {
  it('глифы типов фильтра — 64×64, белые, с прозрачными углами и сглаженным краем', () => {
    for (const glyph of [kindReserve(), kindTransport(), kindDepot()]) {
      assert.equal(glyph.width, KIND_SIZE);
      assert.equal(glyph.height, KIND_SIZE);
      let painted = 0;
      let soft = 0;
      for (let y = 0; y < KIND_SIZE; y++) {
        for (let x = 0; x < KIND_SIZE; x++) {
          const alpha = alphaAt(glyph, x, y);
          if (alpha > 0) {
            painted++;
            soft += alpha < 255 ? 1 : 0;
            const i = (y * KIND_SIZE + x) * 4;
            assert.deepEqual([...glyph.data.slice(i, i + 3)], [255, 255, 255]);
          }
        }
      }
      assert.ok(painted > 300 && painted < 1600, 'фигура не слишком мала и не слишком велика: ' + painted);
      assert.ok(soft > 40, 'край должен быть сглажен');
      for (const [x, y] of [[0, 0], [KIND_SIZE - 1, 0], [0, KIND_SIZE - 1], [KIND_SIZE - 1, KIND_SIZE - 1]] as const) {
        assert.equal(alphaAt(glyph, x, y), 0);
      }
    }
  });

  it('замок симметричен, с просветом дужки и скважиной', () => {
    const lock = kindReserve();
    assert.equal(alphaAt(lock, 32, 22), 0, 'просвет дужки');
    assert.equal(alphaAt(lock, 32, 42), 0, 'скважина');
    assert.equal(alphaAt(lock, 32, 16), 255, 'дужка');
    assert.equal(alphaAt(lock, 20, 50), 255, 'корпус');
    for (let y = 0; y < KIND_SIZE; y++) {
      for (let x = 0; x < 32; x++) {
        assert.equal(alphaAt(lock, x, y), alphaAt(lock, KIND_SIZE - 1 - x, y));
      }
    }
  });

  it('стрелки транспорта встречные: верхняя вправо, нижняя влево', () => {
    const arrows = kindTransport();
    assert.equal(alphaAt(arrows, 12, 22), 255, 'верхнее оперение слева');
    assert.equal(alphaAt(arrows, 12, 36), 0, 'над нижней стрелкой пусто');
    assert.equal(alphaAt(arrows, 12, 48), 0, 'под нижней стрелкой пусто');
    assert.ok(alphaAt(arrows, 54, 22) > 0, 'верхнее остриё справа');
    assert.equal(alphaAt(arrows, 54, 42), 255, 'нижнее оперение справа');
    assert.ok(alphaAt(arrows, 10, 42) > 0, 'нижнее остриё слева');
    assert.equal(alphaAt(arrows, 54, 12), 0, 'над верхним остриём пусто');
  });

  it('склад — полый ромб и два шеврона под ним', () => {
    const layers = kindDepot();
    assert.equal(alphaAt(layers, 32, 17), 0, 'центр верхнего ромба пуст');
    assert.equal(alphaAt(layers, 22, 27), 0, 'задние грани нижних слоёв не рисуются');
    assert.ok(alphaAt(layers, 22, 37) > 0, 'передняя грань среднего слоя');
    assert.ok(alphaAt(layers, 32, 9) > 0 && alphaAt(layers, 32, 25) > 0, 'верхняя и нижняя грань ромба');
    assert.ok(alphaAt(layers, 32, 40) > 0 && alphaAt(layers, 32, 55) > 0, 'нижние грани шевронов');
    assert.equal(alphaAt(layers, 32, 32), 0, 'между шевронами пусто');
    assert.equal(alphaAt(layers, 32, 50), 0, 'под средним шевроном пусто');
  });
  it('blendPixel кладёт цвет по покрытию и игнорирует выход за край', () => {
    const canvas = blank(2, 2);
    blendPixel(canvas, 0, 0, [255, 0, 0, 255], 1);
    blendPixel(canvas, 1, 0, [255, 0, 0, 255], 0.5);
    blendPixel(canvas, 5, 5, [255, 0, 0, 255], 1);
    assert.equal(alphaAt(canvas, 0, 0), 255);
    assert.equal(alphaAt(canvas, 1, 0), 128);
    assert.equal(alphaAt(canvas, 0, 1), 0);
  });

  it('scale усредняет по площади и даёт нужный размер', () => {
    const source = blank(4, 4);
    for (let i = 0; i < 8; i++) {
      source.data.set([255, 255, 255, 255], i * 4);
    }
    const small = scale(source, 2, 2);
    assert.equal(small.width, 2);
    assert.equal(small.height, 2);
    assert.equal(alphaAt(small, 0, 0), 255);
    assert.equal(alphaAt(small, 0, 1), 0);
  });

  it('withinArc учитывает переход через 0', () => {
    assert.equal(withinArc(0, -0.5, 0.5), true);
    assert.equal(withinArc(Math.PI, -0.5, 0.5), false);
    assert.equal(withinArc(-Math.PI / 2, -Math.PI, 0), true);
  });

  it('полный оборот — весь круг', () => {
    assert.equal(withinArc(1, -Math.PI, Math.PI), true);
    const canvas = blank(40, 40);
    drawArc(canvas, 20, 20, 15, -Math.PI, Math.PI, 2, [255, 255, 255, 255]);
    assert.ok(alphaAt(canvas, 20, 5) > 0 && alphaAt(canvas, 20, 34) > 0 && alphaAt(canvas, 5, 20) > 0, 'круг не замкнут');
  });

  it('drawArc рисует на окружности внутри дуги и не рисует вне её', () => {
    const canvas = blank(40, 40);
    drawArc(canvas, 20, 20, 15, -Math.PI / 2 - 0.3, -Math.PI / 2 + 0.3, 3, [255, 255, 255, 255]);
    assert.ok(alphaAt(canvas, 20, 5) > 0, 'нет пикселя на вершине дуги');
    assert.equal(alphaAt(canvas, 20, 20), 0, 'закрашен центр');
    assert.equal(alphaAt(canvas, 20, 34), 0, 'закрашена противоположная сторона');
  });

  it('пунктир оставляет пропуски', () => {
    const solidArc = blank(60, 60);
    const dashed = blank(60, 60);
    drawArc(solidArc, 30, 30, 25, 0, Math.PI, 3, [255, 255, 255, 255]);
    drawArc(dashed, 30, 30, 25, 0, Math.PI, 3, [255, 255, 255, 255], 6);
    const count = (image: typeof solidArc): number => {
      let n = 0;
      for (let i = 3; i < image.data.length; i += 4) {
        if ((image.data[i] ?? 0) > 0) {
          n++;
        }
      }
      return n;
    };
    assert.ok(count(dashed) < count(solidArc) * 0.75);
  });

  it('drawArrowHead закрашивает треугольник у острия', () => {
    const canvas = blank(30, 30);
    drawArrowHead(canvas, 25, 15, 0, 12, [255, 255, 255, 255]);
    assert.ok(alphaAt(canvas, 20, 15) > 200, 'нет заливки за остриём');
    assert.equal(alphaAt(canvas, 27, 15), 0, 'заливка впереди острия');
  });

  it('thumbnail и route дают размеры, которые ждут портал и подсказки', () => {
    const icon = solid(64, 64);
    const thumb = thumbnail(icon);
    assert.equal(thumb.width, THUMBNAIL_SIZE);
    assert.equal(thumb.height, THUMBNAIL_SIZE);
    assert.equal(alphaAt(thumb, 0, 0), 255, 'у картинки мода должен быть фон');
    const path = route(solid(128, 128), solid(128, 128), icon);
    assert.equal(path.width, ROUTE_WIDTH);
    assert.equal(path.height, ROUTE_HEIGHT);
    assert.equal(alphaAt(path, 0, 0), 0, 'фон подсказки прозрачный');
  });
});
