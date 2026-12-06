// Regenerates everything under assets/, levels/, docs/ and demo/ from the sources.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import { buildTileset, atlasImage, toRGBA, TILE } from '../src/tileset/tileset.js';
import { THEMES, SLOTS, skyBands } from '../src/tileset/palette.js';
import { buildBackground, HORIZON_ABOVE_GROUND } from '../src/tileset/background.js';
import { Img } from '../src/tileset/img.js';
import { COIN_FRAMES } from '../src/tileset/art.js';
import { buildProps, PROP_SETS } from '../src/tileset/props.js';
import { VERT, SIGNAL_FRAG, PHOSPHOR_FRAG, BLUR_FRAG, TUBE_FRAG } from '../src/shader/crt.js';
import { encodePNG } from '../src/core/png.js';
import { EXAMPLES } from '../src/level/examples.js';
import { generateLevel } from '../src/level/generator.js';
import { renderLevel } from '../src/level/render.js';
import { levelToTiled, tilesetToTiled } from '../src/level/tiled.js';
import { playtest } from '../src/engine/bot.js';
import { levelRules } from '../src/level/rules.js';

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const out = (rel, data) => { const f = path.join(root, rel); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, data); console.log('wrote', rel); };
const json = (v) => JSON.stringify(v);

const ts = buildTileset();
const atlas = atlasImage(ts);
for (const theme of Object.keys(THEMES)) {
  out(`assets/tileset-${theme}.png`, encodePNG(atlas.w, atlas.h, toRGBA(atlas, theme)));
  // contact sheet on the theme's sky colour, for the README
  const rgba = toRGBA(atlas, theme), sky = THEMES[theme].sky[1];
  for (let i = 0; i < rgba.length; i += 4) if (!rgba[i + 3]) { rgba[i] = parseInt(sky.slice(1, 3), 16); rgba[i + 1] = parseInt(sky.slice(3, 5), 16); rgba[i + 2] = parseInt(sky.slice(5, 7), 16); rgba[i + 3] = 255; }
  out(`docs/tileset-${theme}.png`, encodePNG(atlas.w, atlas.h, rgba));
}
// the spinning coin on its own: an 8-frame strip at game size, and a 4x copy to look at
{
  const strip = new Img(COIN_FRAMES * TILE, TILE);
  for (let f = 0; f < COIN_FRAMES; f++) strip.blit(ts.tiles[ts.names[`coin_${f}`]].img, f * TILE, 0);
  const rgba = toRGBA(strip, 'meadow'), Z = 4, big = new Uint8Array(strip.w * Z * strip.h * Z * 4);
  for (let y = 0; y < strip.h * Z; y++) for (let x = 0; x < strip.w * Z; x++) for (let k = 0; k < 4; k++) big[(y * strip.w * Z + x) * 4 + k] = rgba[((y / Z | 0) * strip.w + (x / Z | 0)) * 4 + k];
  out('assets/coin-sheet.png', encodePNG(strip.w, strip.h, rgba));
  out('docs/coin-sheet.png', encodePNG(strip.w * Z, strip.h * Z, big));
}
// parallax backgrounds: one sheet per theme (layers stacked top to bottom) plus the scroll table
const bgMeta = {};
for (const theme of Object.keys(THEMES)) {
  const bg = buildBackground(theme), H = bg.layers.reduce((n, l) => n + l.h, 0), sheet = new Img(bg.width, H);
  let y = 0;
  bgMeta[theme] = { image: `bg-${theme}.png`, sky: THEMES[theme].sky, horizonAboveGround: HORIZON_ABOVE_GROUND, layers: bg.layers.map((l) => { sheet.blit(l.img, 0, y); const m = { name: l.name, srcY: y, w: l.w, h: l.h, y: l.y, factor: l.factor, factor2: l.factor2, drift: l.drift, lineScroll: !!l.line, once: !!l.once, pinTop: l.pin === 'top', fillBelow: l.fill ? THEMES[theme].colors[SLOTS[l.fill]] : undefined }; y += l.h; return m; }) };
  out(`assets/bg-${theme}.png`, encodePNG(sheet.w, sheet.h, toRGBA(sheet, theme)));
}
out('assets/backgrounds.json', JSON.stringify(bgMeta, null, 1));
// big set pieces: one sheet per theme, laid out left to right
// Packed in rows no wider than 4096px (a safe texture size everywhere, including browsers);
// an animated prop's frames sit side by side in one row.
const props = Object.values(buildProps()), propMeta = {}, MAX_W = 4096;
let px = 0, py = 0, rowH = 0, sheetW = 0;
for (const p of props) {
  const need = (p.w + 4) * p.frames.length;
  if (px + need > MAX_W) { px = 0; py += rowH + 4; rowH = 0; }
  propMeta[p.name] = { x: px, y: py, w: p.w, h: p.h, frames: p.frames.length, frameStep: p.w + 4, sky: p.sky, sink: p.sink };
  px += need; rowH = Math.max(rowH, p.h); sheetW = Math.max(sheetW, px);
}
const propSheet = new Img(sheetW, py + rowH);
for (const p of props) p.frames.forEach((f, i) => propSheet.blit(f, propMeta[p.name].x + i * (p.w + 4), propMeta[p.name].y));
for (const theme of Object.keys(THEMES)) {
  out(`assets/props-${theme}.png`, encodePNG(propSheet.w, propSheet.h, toRGBA(propSheet, theme)));
  const rgba = toRGBA(propSheet, theme), sky = THEMES[theme].sky[1];
  for (let i = 0; i < rgba.length; i += 4) if (!rgba[i + 3]) { rgba[i] = parseInt(sky.slice(1, 3), 16); rgba[i + 1] = parseInt(sky.slice(3, 5), 16); rgba[i + 2] = parseInt(sky.slice(5, 7), 16); rgba[i + 3] = 255; }
  out(`docs/props-${theme}.png`, encodePNG(propSheet.w, propSheet.h, rgba));
}
out('assets/props.json', JSON.stringify({ props: propMeta, sets: PROP_SETS }, null, 1));
out('assets/tileset.tsj', json(tilesetToTiled(ts, 'tileset-meadow.png', atlas.w, atlas.h)));
// engine-side metadata: collision masks, angles, autotile table, prefab stamps
out('assets/tileset.json', json({
  tileSize: ts.tileSize, columns: ts.columns,
  tiles: ts.tiles.map((t) => t && { id: t.id, name: t.name, kind: t.kind, block: t.block, path: t.path, belt: t.belt, frames: t.frames, mask: t.mask, ang: t.ang }),
  names: ts.names, ground: Array.from(ts.ground),
  prefabs: Object.fromEntries(Object.entries(ts.prefabs).map(([k, p]) => [k, { w: p.w, h: p.h, colOff: p.colOff, rowOff: p.rowOff, width: p.width, dy: p.dy, cliff: p.cliff, cells: p.cells, objects: p.objects }])),
}));

const levels = EXAMPLES.map((e) => ({ id: e.id, level: e.build(ts) }));
// one generated zone per theme, all three acts of each (previews only for Act 1)
for (const [seed, theme] of [[7, 'meadow'], [21, 'cavern'], [1984, 'dusk'], [303, 'factory'], [404, 'frost'], [505, 'sky'], [606, 'ruins']]) {
  for (const act of [1, 2, 3]) levels.push({ id: `${theme}-act${act}`, level: generateLevel(ts, { seed, act, theme, length: 560 }), preview: act === 1, zone: true });
}
for (const dir of ['levels', 'docs']) for (const f of fs.readdirSync(path.join(root, dir))) if (/^(generated-|\w+-act\d)/.test(f)) fs.rmSync(path.join(root, dir, f)); // stale outputs
for (const { id, level, preview = true } of levels) {
  const test = playtest(ts, level);
  level.rules = levelRules(test.frames, test.gems || 0);
  console.log(`${id}: ${level.width}x${level.height}, bot ${test.ok ? `finished in ${test.frames} frames` : `FAILED (${test.reason} at x=${test.x})`}`);
  if (!preview) continue; // Tiled files and previews for the hand-made levels and each zone's Act 1
  out(`levels/${id}.tmj`, json(levelToTiled(ts, level)));
  const im = renderLevel(ts, level, level.theme, level.height > 40 ? 4 : 1);
  out(`docs/${id}.png`, encodePNG(im.w, im.h, im.rgba));
}

// ---- Godot project assets (godot/assets): the same sheets and levels, plus the tables the port reads
{
  const G = 'godot/assets';
  fs.rmSync(path.join(root, G, 'levels'), { recursive: true, force: true }); // no stale levels in the export
  for (const f of fs.readdirSync(path.join(root, 'assets'))) if (/\.(png|json)$/.test(f) && f !== 'tileset.tsj') out(`${G}/${f}`, fs.readFileSync(path.join(root, 'assets', f)));
  out(`${G}/themes.json`, json(Object.fromEntries(Object.entries(THEMES).map(([k, t]) => [k, { label: t.label, sky: skyBands(k), colors: t.colors }]))));
  const index = [];
  const more = [];
  // play order: every zone's three acts in turn, then the hand-made levels as bonus stages
  for (const { id, level } of [...levels.filter((l) => l.zone), ...levels.filter((l) => !l.zone), ...more]) {
    index.push({ id, name: level.name, theme: level.theme });
    out(`${G}/levels/${id}.json`, json({ name: level.name, act: level.act || 1, goal: level.rules.goal, timeLimit: level.rules.timeLimit, physics: level.physics, theme: level.theme, width: level.width, height: level.height, terrain: Array.from(level.terrain), decor: Array.from(level.decor), objects: level.objects, props: level.props || [], spawn: level.spawn }));
  }
  out(`${G}/levels/index.json`, json(index));
}

// the CRT shader as plain GLSL files, for use outside the demo
for (const [name, text] of Object.entries({ 'crt.vert': VERT, 'crt-1-signal.frag': SIGNAL_FRAG, 'crt-2-phosphor.frag': PHOSPHOR_FRAG, 'crt-3-blur.frag': BLUR_FRAG, 'crt-4-tube.frag': TUBE_FRAG })) out(`assets/shaders/${name}`, text.trimStart() + '\n');

// playable demo: one self-contained HTML file
const worker = await build({ entryPoints: [path.join(root, 'src/web/gen-worker.js')], bundle: true, format: 'iife', minify: true, write: false, target: 'es2020' });
const bundle = await build({ entryPoints: [path.join(root, 'src/web/main.js')], bundle: true, format: 'iife', minify: true, write: false, target: 'es2020', define: { __GEN_WORKER__: JSON.stringify(worker.outputFiles[0].text) } });
const page = fs.readFileSync(path.join(root, 'src/web/page.html'), 'utf8').replace('/*__BUNDLE__*/', () => bundle.outputFiles[0].text.replace(/<\/script/g, '<\\/script'));
out('demo/index.html', `<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">\n</head>\n<body>\n${page}\n</body>\n</html>\n`);
const frag = process.argv.indexOf('--fragment');
if (frag > 0) { fs.writeFileSync(process.argv[frag + 1], page); console.log('wrote fragment', process.argv[frag + 1]); }
