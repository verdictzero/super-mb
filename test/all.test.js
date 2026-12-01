import test from 'node:test';
import assert from 'node:assert/strict';
import { buildTileset, normalizeBlob } from '../src/tileset/tileset.js';
import { EXAMPLES } from '../src/level/examples.js';
import { generateLevel } from '../src/level/generator.js';
import { levelToTiled, levelFromTiled } from '../src/level/tiled.js';
import { playtest } from '../src/engine/bot.js';
import { Sim, PHYS } from '../src/engine/sim.js';
const PHYS_DASH = PHYS.dash;
import { LevelBuilder } from '../src/level/builder.js';
import { TILE } from '../src/core/units.js';

const ts = buildTileset();

test('tileset: 47 ground autotiles, slope and loop metadata', () => {
  assert.equal(new Set(Array.from({ length: 256 }, (_, m) => normalizeBlob(m))).size, 47);
  assert.equal(new Set(ts.ground).size, 47);
  assert.deepEqual(ts.tiles[ts.names.ground_0].ang, [0, 90, 180, 270]);
  assert.equal(ts.tiles[ts.names['ramp45_up_1:1,0']].ang[0], 45);
  const paths = new Set(ts.prefabs.loop6.cells.flat().filter(Boolean).map((id) => ts.tiles[id].path));
  assert.deepEqual([...paths].sort(), ['A', 'B', undefined].sort());
});

const track = (pieces) => { const b = new LevelBuilder(ts, { height: 40, ground: 32 }); b.flat(12); pieces(b); b.flat(30); return b.finish(); };
const runRight = (level, frames) => {
  const sim = new Sim(ts, level);
  let topped = false;
  for (let i = 0; i < frames; i++) { sim.step({ right: true }); if (sim.p.grounded && sim.p.ang > 150 && sim.p.ang < 210) topped = true; }
  return { sim, topped };
};

for (const name of ['loop6', 'loop10']) {
  test(`${name}: a boosted run goes over the top and out the far side`, () => {
    const level = track((b) => b.runUp(6).piece(name));
    const L = level.objects.find((o) => o.type === 'loop');
    const { sim, topped } = runRight(level, 400);
    assert.ok(topped, 'was upside down on the ceiling');
    assert.ok(sim.p.x > L.x + L.w + TILE, 'exited to the right');
    assert.equal(sim.p.path, 'B');
  });
}
test('loop10: from a standing start you slide back down instead of clipping through', () => {
  const b = new LevelBuilder(ts); b.flat(6).piece('loop10').flat(30);
  const level = b.finish(), L = level.objects.find((o) => o.type === 'loop');
  const sim = new Sim(ts, level);
  let topped = false;
  for (let i = 0; i < 240; i++) { sim.step({ right: true }); if (sim.p.grounded && sim.p.ang > 150 && sim.p.ang < 210) topped = true; }
  assert.ok(!topped);
  assert.ok(sim.p.x < L.x + L.w && sim.p.y < L.y + L.h + TILE / 2 && !sim.p.dead);
});
test('quarter pipe launches a fast runner upward', () => {
  const level = track((b) => b.runUp(6).piece('qp_up'));
  const sim = new Sim(ts, level);
  let minY = Infinity;
  for (let i = 0; i < 200; i++) { sim.step({ right: true }); minY = Math.min(minY, sim.p.y); }
  assert.ok(minY < level.spawn.y - 5 * TILE, `peak ${level.spawn.y - minY}px above start`);
});

for (const e of EXAMPLES) test(`example ${e.id} is completable`, () => { const r = playtest(ts, e.build(ts)); assert.ok(r.ok, JSON.stringify(r)); });

test('generator: deterministic, tall, multi-tiered and validated on both routes', () => {
  const a = generateLevel(ts, { seed: 42, length: 360 }), b = generateLevel(ts, { seed: 42, length: 360 });
  assert.deepEqual(a.terrain, b.terrain);
  assert.notDeepEqual(a.terrain, generateLevel(ts, { seed: 43, length: 360, validate: false }).terrain);
  let tiers = 0, basements = 0, tall = 0;
  for (let seed = 1; seed <= 8; seed++) {
    const L = generateLevel(ts, { seed, length: 360, flow: (seed % 3) / 2, difficulty: (seed % 5) / 4 });
    assert.ok(L.meta.validated, `seed ${seed}`);
    assert.ok(L.height >= 100 && L.width >= 250 && L.objects.some((o) => o.type === "goal"));
    const names = L.meta.pieces.map((p) => p.piece);
    tiers += names.filter((n) => n.startsWith('tier')).length; basements += names.filter((n) => n === 'basement').length; tall += names.filter((n) => n === 'tallLoop').length;
    const rows = L.objects.filter((o) => o.type === 'gem').map((o) => o.y / TILE);
    assert.ok(Math.max(...rows) - Math.min(...rows) > 20, `seed ${seed} spans ${Math.max(...rows) - Math.min(...rows)} rows`); // Act 1, the gentlest act
  }
  assert.ok(tiers >= 8 && basements >= 2 && tall >= 3, JSON.stringify({ tiers, basements, tall }));
});
for (const name of ['loop14', 'loop18']) test(`${name}: boosted run completes the tall loop`, () => {
  const level = track((b) => b.runUp(8).piece(name));
  const L = level.objects.find((o) => o.type === 'loop');
  const { sim, topped } = runRight(level, 600);
  assert.ok(topped && sim.p.x > L.x + L.w + TILE);
});

test('Tiled export round-trips', () => {
  const L = EXAMPLES[0].build(ts), back = levelFromTiled(JSON.parse(JSON.stringify(levelToTiled(ts, L))));
  assert.deepEqual(back.terrain, L.terrain);
  assert.equal(back.objects.length, L.objects.length);
  assert.ok(playtest(ts, back).ok);
});

test('checkpoints: touching a lamp moves the respawn point', () => {
  const b = new LevelBuilder(ts); b.flat(10).checkpoint(0).flat(10).gap(40);
  const level = b.finish(), sim = new Sim(ts, level);
  for (let i = 0; i < 600 && !sim.p.dead; i++) sim.step({ right: true });
  assert.equal(sim.p.why, 'fell');
  sim.reset(true);
  assert.ok(sim.p.x > 9 * TILE && sim.objs.find((o) => o.type === 'checkpoint').on);
  sim.reset();
  assert.equal(sim.p.x, level.spawn.x);
});

test('factory: belts carry, vents lift, presses only catch jumpers, acid kills', () => {
  const mk = (fn) => { const b = new LevelBuilder(ts, { theme: 'factory', height: 40, ground: 30 }); b.flat(2); fn(b); b.flat(20); return new Sim(ts, b.finish()); }; // the player starts on column 3
  let sim = mk((b) => b.belt(12, 1));
  for (let i = 0; i < 120; i++) sim.step({});
  assert.ok(sim.p.x > sim.level.spawn.x + 3 * TILE, 'standing still on a belt moves you');
  sim = mk((b) => b.vent(1, 0).flat(2));
  let top = Infinity;
  for (let i = 0; i < 200; i++) { sim.step({}); top = Math.min(top, sim.p.y); }
  assert.ok(top < sim.level.spawn.y - 6 * TILE, 'vent launches');
  const hall = (b) => b.overhang(10, 4, 2, -2).crusher(1, 4, 90).crusher(4, 4, 90).flat(6);
  sim = mk(hall);
  for (let i = 0; i < 300; i++) sim.step({ right: i > 20 });
  assert.ok(!sim.p.dead, 'rolling under the presses is safe');
  sim = mk(hall);
  for (let i = 0; i < 300 && !sim.p.dead; i++) sim.step({ jump: i % 12 < 8 });
  assert.equal(sim.p.why, 'crushed');
  sim = mk((b) => b.acid(3));
  for (let i = 0; i < 200 && !sim.p.dead; i++) sim.step({ right: true });
  assert.ok(sim.p.dead);
  assert.ok(generateLevel(ts, { seed: 5, theme: 'factory', length: 360 }).meta.pieces.some((q) => ['conveyor', 'acidVat', 'beltVat', 'press', 'ventShelf'].includes(q.piece)));
});

test('zones: three acts share a theme and name, and get longer and harder', () => {
  const acts = [1, 2, 3].map((act) => generateLevel(ts, { seed: 77, act, length: 360 }));
  assert.deepEqual(acts.map((L) => L.act), [1, 2, 3]);
  assert.equal(new Set(acts.map((L) => L.theme)).size, 1);
  assert.equal(new Set(acts.map((L) => L.name)).size, 1);
  assert.ok(acts[0].meta.difficulty < acts[1].meta.difficulty && acts[1].meta.difficulty < acts[2].meta.difficulty);
  assert.ok(acts[0].meta.length < acts[2].meta.length);
  for (const L of acts) assert.ok(L.meta.validated, `act ${L.act}`);
  const full = generateLevel(ts, { seed: 78, act: 2, validate: false });
  assert.ok(full.width >= 1000, `default Act 2 is ${full.width} tiles wide`);
});

test('loop-ramps: a chain of loops climbs and another drops, and both can be played through', () => {
  const b = new LevelBuilder(ts, { height: 60, ground: 44 });
  b.flat(10);
  for (let i = 0; i < 3; i++) b.runUp(6).piece('loop6').flat(2).piece('ramp45_up_3').flat(3);
  const top = b.g;
  for (let i = 0; i < 3; i++) b.runUp(6).piece('loop6').flat(2).piece('sdrop').flat(3);
  b.flat(4).goal();
  const level = b.finish();
  assert.equal(top, 44 - 9);
  assert.equal(b.g, top + 12);
  const r = playtest(ts, level, { trace: true });
  assert.ok(r.ok, JSON.stringify({ ...r, path: undefined }));
  const ys = r.path.map(([, y]) => y);
  assert.ok(Math.min(...ys) < 35 * TILE && Math.max(...ys) > 46 * TILE, 'the run went up through the loops and back down');
});

test('spin dash: a long 45-degree ramp beats a runner but not a spin dash, and the bot works that out', () => {
  const b = new LevelBuilder(ts, { height: 40, ground: 32 });
  b.flat(12).piece('ramp45_up_12').flat(10).goal();
  const level = b.finish();
  let sim = new Sim(ts, level), top = Infinity;
  for (let i = 0; i < 400; i++) { sim.step({ right: true }); top = Math.min(top, sim.p.y); }
  assert.ok(level.spawn.y - top < 8 * TILE, 'running stalls part way up');
  sim = new Sim(ts, level);
  for (let i = 0; i < 30; i++) sim.step({});
  for (let i = 0; i < 10 && !sim.p.crouch; i++) sim.step({ down: true });
  assert.ok(sim.p.crouch, 'holding down while stopped crouches');
  for (let k = 0; k < 8; k++) sim.step({ down: true, jump: k % 2 === 0 });
  assert.ok(sim.p.grounded && sim.p.rev > 0, 'tapping jump while crouched revs instead of jumping');
  sim.step({});
  assert.ok(sim.p.gsp > PHYS_DASH, 'letting go launches');
  top = Infinity;
  for (let i = 0; i < 300; i++) { sim.step({ right: true }); top = Math.min(top, sim.p.y); }
  assert.ok(level.spawn.y - top >= 12 * TILE, 'the spin dash reaches the top');
  const r = playtest(ts, level);
  assert.ok(r.ok, JSON.stringify(r));
});

test('spin dash roll destroys enemies it runs into; a plain run into one is fatal', () => {
  const mk = () => { const b = new LevelBuilder(ts, { height: 40, ground: 32 }); b.flat(12).enemy(0).flat(30).goal(); return new Sim(ts, b.finish()); };
  let sim = mk();
  for (let i = 0; i < 30; i++) sim.step({});
  for (let i = 0; i < 10 && !sim.p.crouch; i++) sim.step({ down: true });
  for (let k = 0; k < 6; k++) sim.step({ down: true, jump: k % 2 === 0 });
  sim.step({});
  assert.ok(sim.p.rolling, 'a spin dash leaves you rolling');
  for (let i = 0; i < 120 && !sim.p.dead; i++) sim.step({});
  assert.ok(!sim.p.dead && !sim.objs.find((o) => o.type === 'walker').alive, 'the roll went through the enemy');
  sim = mk();
  for (let i = 0; i < 400 && !sim.p.dead; i++) sim.step({ right: true });
  assert.equal(sim.p.why, 'enemy');
});
