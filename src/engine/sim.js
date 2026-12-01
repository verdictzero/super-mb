import { TILE, S } from '../core/units.js';
// Deterministic 60fps simulation: momentum physics on pixel-mask terrain.
// The player is a ball that follows surfaces through 360 degrees using per-tile angles,
// which is what makes quarter pipes and loops work. No rendering in here, so the same
// code drives the browser demo, the tests and the generator's playtest bot.
const SH = Math.log2(TILE), MK = TILE - 1;
// speeds are px/frame; everything is authored on a 16px grid and scaled by S
export const PHYS = {
  acc: 0.07 * S, dec: 0.5 * S, frc: 0.06 * S, top: 6 * S, max: 14 * S,
  jump: 5.6 * S, jumpCut: 2.5 * S, grav: 0.21875 * S, air: 0.09375 * S,
  slope: 0.125 * S, slopeFloor: 0.0875 * S, // slope pull (gentler while on floor-ish angles so 45s are walkable)
  slip: 2.5 * S,      // below this speed you fall off walls and ceilings
  boost: 10 * S, spring: 9 * S,
  dash: 8 * S, revMax: 8 * S, revStep: 2 * S, // spin dash: launch at dash + rev / 2; each jump tap adds revStep
  r: 14 * S, sens: 10 * S,  // body radius (the ball is a bit under two tiles across), sensor spread
};
const DIRS = [[0, 1], [1, 0], [0, -1], [-1, 0]]; // sensor direction for floor / right wall / ceiling / left wall
const RAD = Math.PI / 180;
export const VENT_CYCLE = 140, VENT_ON = 50;
// 0..1 extension of a press over its cycle: wait, slam, hold, retract
export function crusherExt(f) { const t = ((f % 160) + 160) % 160; return t < 70 ? 0 : t < 78 ? (t - 70) / 8 : t < 104 ? 1 : 1 - (t - 104) / 56; }
export const modeOf = (ang) => Math.floor((((ang + 45) % 360) + 360) % 360 / 90);

export class Sim {
  constructor(ts, level) {
    this.ts = ts; this.level = level;
    this.w = level.width; this.h = level.height;
    // a level can change how the ground grips: level.physics = { frc, dec } multiplies friction and braking (ice)
    this.frc = PHYS.frc * ((level.physics && level.physics.frc) ?? 1); this.dec = PHYS.dec * ((level.physics && level.physics.dec) ?? 1);
    // Falling is fatal once you are below everything that could catch you: per column, a few
    // tiles under the lowest solid tile in that column or the six either side (so a pit is as deep
    // as the ground around it).
    const low = new Int32Array(this.w).fill(-1);
    for (let x = 0; x < this.w; x++) for (let y = this.h - 1; y >= 0; y--) { const id = level.terrain[y * this.w + x]; if (id && ts.tiles[id].mask) { low[x] = y; break; } }
    this.killY = new Float64Array(this.w);
    for (let x = 0; x < this.w; x++) { let m = -1; for (let k = -6; k <= 6; k++) m = Math.max(m, low[Math.max(0, Math.min(this.w - 1, x + k))]); this.killY[x] = (m < 0 ? this.h : Math.min(this.h, m + 5)) * TILE + 24 * S; }
    this.reset();
  }
  reset(fromCheckpoint = false) {
    const check = fromCheckpoint ? this.check : null, lit = fromCheckpoint && this.objs ? this.objs.filter((o) => o.on).map((o) => o.x) : [];
    const L = this.level;
    this.terrain = L.terrain.slice();
    this.loops = L.objects.filter((o) => o.type === 'loop');
    this.objs = L.objects.filter((o) => o.type !== 'loop').map((o) => ({ ...o, alive: true, vx: -0.4 * S, y0: o.y, on: lit.includes(o.x) }));
    this.check = check;
    this.goalX = (L.objects.find((o) => o.type === 'goal') || { x: (this.w - 2) * TILE }).x;
    this.p = { x: (check || L.spawn).x, y: (check || L.spawn).y, xsp: 0, ysp: 0, gsp: 0, ang: 0, grounded: false, path: 'A', lock: 0, jumping: false, jumpHeld: false, dead: false, won: false, gems: 0, spin: 0, face: 1, hitWall: false, crouch: false, rev: 0, skid: false, rolling: false };
    this.frame = 0; this.frozen = false; this.events = [];
  }
  // cheap copy for look-ahead rollouts; never mutates the terrain
  fork() {
    const s = Object.create(Sim.prototype);
    Object.assign(s, this);
    s.p = { ...this.p }; s.objs = this.objs.map((o) => ({ ...o })); s.frozen = true; s.events = [];
    return s;
  }
  tileAt(px, py) {
    const tx = px >> SH, ty = py >> SH;
    if (tx < 0 || tx >= this.w || ty < 0 || ty >= this.h) return null;
    const id = this.terrain[ty * this.w + tx];
    return id ? this.ts.tiles[id] : null;
  }
  solid(px, py, path, oneway = false) {
    if (px < 0 || px >= this.w * TILE) return true; // level side walls
    const t = this.tileAt(px, py);
    if (!t || !t.mask) return false;
    if (t.kind === 'oneway' && !oneway) return false;
    if (t.path && t.path !== path) return false;
    return ((t.mask[py & MK] >>> (px & MK)) & 1) === 1;
  }
  // Cast from (ox, oy) along (dx, dy). Returns the index of the first solid pixel
  // (0 = origin; negative when the origin is already inside solid), or null.
  cast(ox, oy, dx, dy, path, oneway = false, limit = 24 * S) {
    const x = Math.floor(ox), y = Math.floor(oy);
    if (oneway && this.solid(x, y, path, true) && !this.solid(x, y, path, false)) oneway = false; // inside a plank: ignore it
    if (!this.solid(x, y, path, oneway)) {
      for (let i = 1; i <= limit; i++) if (this.solid(x + dx * i, y + dy * i, path, oneway)) return { i, t: this.tileAt(x + dx * i, y + dy * i), x: x + dx * i, y: y + dy * i };
      return null;
    }
    for (let j = 1; j <= TILE; j++) if (!this.solid(x - dx * j, y - dy * j, path, oneway)) return { i: 1 - j, t: this.tileAt(x - dx * (j - 1), y - dy * (j - 1)), x: x - dx * (j - 1), y: y - dy * (j - 1) };
    return { i: -TILE, t: this.tileAt(x, y), x, y };
  }
  // nearest surface under the two "foot" sensors for the given mode
  _feet(mode, oneway) {
    const p = this.p, [dx, dy] = DIRS[mode];
    let best = null;
    for (const s of [-PHYS.sens, PHYS.sens]) {
      const c = this.cast(p.x + dy * s, p.y - dx * s, dx, dy, p.path, oneway, PHYS.r + 14 * S);
      if (c && c.i - PHYS.r >= -14 * S && (!best || c.i < best.i)) best = c;
    }
    return best;
  }
  _angleFrom(hit, mode) { const a = hit.t && hit.t.ang ? hit.t.ang[mode] : null; return a == null ? mode * 90 : a; }

  step(input) {
    const p = this.p;
    if (p.dead || p.won) return;
    this.frame++;
    if (this.events.length > 64) this.events.length = 0;
    p.hitWall = false;
    if (p.lock > 0) p.lock--;
    const dir = p.lock > 0 ? 0 : (input.right ? 1 : 0) - (input.left ? 1 : 0);
    if (dir) p.face = dir;
    const pressed = input.jump && !p.jumpHeld;
    p.jumpHeld = !!input.jump;
    this._down = !!input.down;
    if (p.grounded) this._ground(dir, pressed); else this._air(dir, input.jump);
    p.spin += (p.grounded ? p.gsp : p.xsp) / PHYS.r;
    this._paths();
    this._objects(input);
    if (p.y > this.killY[Math.max(0, Math.min(this.w - 1, p.x >> SH))]) this._die('fell');
    if (p.x >= this.goalX && !p.dead) p.won = true;
  }

  _ground(dir, jumpPressed) {
    const p = this.p, P = PHYS;
    let mode = modeOf(p.ang);
    // Spin dash: hold down while (nearly) stopped on level-ish ground to crouch, tap jump to rev
    // up, let go of down to launch the way you face.
    if (p.crouch) {
      if (!this._down || mode !== 0) {
        p.gsp = p.face * (P.dash + Math.min(p.rev, P.revMax) / 2); p.crouch = false; p.rev = 0; p.rolling = true;
        this.events.push({ type: 'dash', x: p.x, y: p.y + P.r });
      } else {
        if (jumpPressed) { p.rev = Math.min(P.revMax, p.rev + P.revStep); this.events.push({ type: 'rev', x: p.x, y: p.y + P.r }); }
        p.rev -= p.rev / 32;
        p.spin += 0.3 + p.rev / (40 * S);
        dir = 0; jumpPressed = false;
      }
    } else if (this._down && mode === 0 && Math.abs(p.gsp) < 1 * S) {
      p.crouch = true; p.rev = 0; dir = 0; jumpPressed = false;
    }
    const s = Math.sin(p.ang * RAD);
    if (mode !== 0 || Math.abs(p.gsp) > 0.05 * S || Math.abs(s) > 0.3 || dir) p.gsp -= (mode === 0 ? P.slopeFloor : P.slope) * s;
    if (dir && p.gsp * dir < 0 && Math.abs(p.gsp) > 4 * S && mode === 0) { if (!p.skid) this.events.push({ type: 'brake', x: p.x, y: p.y + P.r }); p.skid = true; } else p.skid = false; // for the skid sound
    if (dir) {
      if (p.gsp * dir < 0) { p.gsp += this.dec * dir; if (p.gsp * dir > 0) p.gsp = 0.5 * S * dir; }
      else if (mode === 0 && Math.abs(p.gsp) < P.top) p.gsp = dir * Math.min(P.top, Math.abs(p.gsp) + P.acc); // no pushing on walls: loops need real speed
    } else if (p.lock === 0) p.gsp -= Math.sign(p.gsp) * Math.min(Math.abs(p.gsp), this.frc);
    p.gsp = Math.max(-P.max, Math.min(P.max, p.gsp));

    if (jumpPressed) { // jump along the surface normal
      const a = p.ang * RAD;
      p.xsp = p.gsp * Math.cos(a) - P.jump * Math.sin(a);
      p.ysp = -p.gsp * Math.sin(a) - P.jump * Math.cos(a);
      p.grounded = false; p.jumping = true; p.ang = 0;
      this.events.push({ type: 'jump', x: p.x, y: p.y });
      return;
    }
    const n = Math.max(1, Math.ceil(Math.abs(p.gsp) / (3 * S)));
    this._belt = 0;
    for (let k = 0; k < n; k++) {
      const a = p.ang * RAD;
      p.x += (p.gsp * Math.cos(a)) / n; p.y -= (p.gsp * Math.sin(a)) / n;
      mode = modeOf(p.ang);
      if (mode === 0 && p.gsp) { // walls only matter while upright
        const sx = Math.sign(p.gsp), c = this.cast(p.x, p.y, sx, 0, p.path, false, P.r + 1);
        if (c && c.i < P.r) { if (c.t && c.t.kind === 'hazard') return this._die('spikes'); p.x += sx * (c.i - P.r); p.gsp = 0; p.hitWall = true; }
      }
      const hit = this._feet(mode, mode === 0);
      if (!hit || hit.i - P.r > 14 * S) { this._leave(); return; }
      const [dx, dy] = DIRS[mode], adj = hit.i - P.r;
      p.x += dx * adj; p.y += dy * adj;
      p.ang = this._angleFrom(hit, mode);
      if (hit.t && hit.t.kind === 'hazard') return this._die('spikes');
      this._belt = (hit.t && hit.t.belt) || 0;
    }
    if (this._belt) p.x += this._belt * 1.5 * S; // conveyor carries you along
    if (p.rolling && Math.abs(p.gsp) < 1.5 * S) p.rolling = false; // a roll lasts until you slow right down
    if (modeOf(p.ang) !== 0 && Math.abs(p.gsp) < P.slip) { this._leave(); p.lock = 30; }
  }
  _leave() {
    const p = this.p, a = p.ang * RAD;
    p.crouch = false; p.rev = 0;
    p.xsp = p.gsp * Math.cos(a); p.ysp = -p.gsp * Math.sin(a);
    p.grounded = false; p.jumping = false; p.ang = 0;
  }
  _land(hit, mode) {
    const p = this.p;
    p.ang = this._angleFrom(hit, mode);
    const a = p.ang * RAD;
    p.gsp = Math.abs(Math.sin(a)) < 0.4 && mode === 0 ? p.xsp : p.xsp * Math.cos(a) - p.ysp * Math.sin(a);
    if (p.ysp > 3 * S) this.events.push({ type: 'land', x: p.x, y: p.y + PHYS.r });
    p.grounded = true; p.jumping = false; p.rolling = false;
  }
  _air(dir, jumpHeld) {
    const p = this.p, P = PHYS;
    p.ysp = Math.min(16 * S, p.ysp + P.grav);
    if (p.jumping && !jumpHeld && p.ysp < -P.jumpCut) p.ysp = -P.jumpCut;
    if (dir && p.xsp * dir < P.top) p.xsp += P.air * dir;
    const n = Math.max(1, Math.ceil(Math.max(Math.abs(p.xsp), Math.abs(p.ysp)) / (3 * S)));
    for (let k = 0; k < n; k++) {
      p.x += p.xsp / n; p.y += p.ysp / n;
      for (const sx of [-1, 1]) {
        const c = this.cast(p.x, p.y, sx, 0, p.path, false, P.r + 1);
        if (c && c.i < P.r && c.i > -P.r) { p.x += sx * (c.i - P.r); if (p.xsp * sx > 0) { p.xsp = 0; p.hitWall = true; } }
      }
      if (p.ysp >= 0) {
        const hit = this._feet(0, true);
        if (hit && hit.i - P.r <= 0) {
          const plank = hit.t && hit.t.kind === 'oneway';
          if (plank && hit.i - P.r < -(p.ysp / n) - 2 * S) continue; // came from below/inside: fall through
          if (hit.t && hit.t.kind === 'hazard') return this._die('spikes');
          p.y += hit.i - P.r;
          this._land(hit, 0);
          return;
        }
      } else {
        const hit = this._feet(2, false);
        if (hit && hit.i - P.r < 0) {
          p.y -= hit.i - P.r;
          const a = this._angleFrom(hit, 2);
          if (hit.t && hit.t.block) { this._bump(hit); p.ysp = 0; }
          else if ((a > 90 && a <= 135) || (a >= 225 && a < 270)) { this._land(hit, 2); return; } // re-attach to curved ceiling
          else p.ysp = 0;
        }
      }
    }
  }
  _bump(hit) {
    if (this.frozen) return;
    const i = (hit.y >> SH) * this.w + (hit.x >> SH), b = hit.t.block;
    if (b === 'bonus') { this.terrain[i] = this.ts.names.used; this.p.gems++; this.events.push({ type: 'bonus', x: hit.x, y: hit.y }); }
    else if (b === 'brick') { this.terrain[i] = 0; this.events.push({ type: 'brick', x: hit.x, y: hit.y }); }
  }
  // Loop path switching. Each loop's lower-left quarter is only solid on path B and its
  // lower-right quarter only on path A. Left of a loop you are on A (so you can run in
  // through the left wall and up the right side); crossing the top flips you to B so the
  // left side catches you and the right wall lets you out. Mirrored when coming from the right.
  _paths() {
    const p = this.p;
    for (const L of this.loops) {
      if (p.x < L.x - 24 * S || p.x > L.x + L.w + 24 * S || p.y < L.y - 8 * S || p.y > L.y + L.h + TILE) continue;
      if (p.x < L.x + 8 * S) p.path = 'A';
      else if (p.x > L.x + L.w - 8 * S) p.path = 'B';
      else if (p.y < L.cy) p.path = p.x < L.cx ? 'B' : 'A';
    }
  }
  _objects(input) {
    const p = this.p, P = PHYS, H = TILE / 2;
    for (const o of this.objs) {
      if (!o.alive || Math.abs(o.x - p.x) > 400 * S) continue;
      if (o.type === 'flyer') o.y = o.y0 + Math.round(Math.sin((this.frame + o.x) / 22) * 0.9 * TILE);
      if (o.type === 'vent') { // steam vent: a spring that only fires part of the time
        const was = o.on;
        o.on = (this.frame + o.phase) % VENT_CYCLE < VENT_ON;
        if (o.on && !was) this.events.push({ type: 'vent', x: o.x + H, y: o.y });
        if (o.on && Math.abs(p.x - (o.x + H)) < P.r + 6 * S && p.y > o.y - 3 * TILE && p.y < o.y + TILE) { p.ysp = -9.5 * S; p.xsp = (p.grounded ? p.gsp : p.xsp) * 0.2; p.grounded = false; p.jumping = false; p.ang = 0; }
        continue;
      }
      if (o.type === 'crusher') { // press: slams down from the ceiling but stops short of the floor, so it only gets you if you jump
        const e0 = o.ext;
        o.ext = crusherExt(this.frame + o.phase) * o.reach;
        if (o.ext >= o.reach && e0 < o.reach) this.events.push({ type: 'slam', x: o.x + TILE, y: o.y + o.ext });
        if (p.x + P.r > o.x && p.x - P.r < o.x + 2 * TILE && p.y - P.r < o.y + o.ext && p.y + P.r > o.y) this._die('crushed');
        continue;
      }
      if (o.type === 'checkpoint') { if (!o.on && Math.abs(p.x - (o.x + H)) < P.r + 6 * S && Math.abs(p.y - o.y) < 2 * TILE) { o.on = true; this.check = { x: o.x + H, y: o.y + TILE - PHYS.r - 1 }; this.events.push({ type: 'check', x: o.x + H, y: o.y }); } continue; }
      if (o.type === 'walker') {
        const f = o.vx < 0 ? -1 : 1;
        if (this.solid(Math.floor(o.x + H + f * 9 * S), o.y + H, 'A') || !this.solid(Math.floor(o.x + H + f * H), o.y + TILE + 1, 'A', true)) o.vx = -o.vx; else o.x += o.vx;
      }
      const dx = p.x - (o.x + H), dy = p.y - (o.y + H);
      if (o.type === 'goal' || Math.abs(dx) > P.r + 6 * S || Math.abs(dy) > P.r + 6 * S) continue;
      if (o.type === 'gem') { o.alive = false; p.gems++; this.events.push({ type: 'gem', x: o.x + H, y: o.y + H }); }
      else if (o.type === 'spring' && dy < 2 * S) { p.ysp = -(o.power ? o.power * S : P.spring); p.xsp = (p.grounded ? p.gsp : p.xsp) * 0.2; this.events.push({ type: 'spring', x: p.x, y: p.y }); // springs send you up, not along
        p.grounded = false; p.jumping = false; p.ang = 0; p.y -= 2 * S; }
      else if (o.type === 'booster' && p.grounded) { if (p.gsp * o.dir < P.boost) { p.gsp = o.dir * P.boost; this.events.push({ type: 'boost', x: p.x, y: p.y }); } }
      else if (o.type === 'walker' || o.type === 'flyer') {
        if (p.rolling && Math.abs(dx) < P.r + 4 * S && Math.abs(dy) < P.r + 4 * S) { // a roll destroys enemies from any side
          o.alive = false; this.events.push({ type: 'bop', x: o.x + H, y: o.y + H });
          if (!p.grounded && p.ysp > 0) p.ysp = input.jump ? -P.jump : -3.5 * S;
        } else if (!p.grounded && p.ysp > 0 && dy < -P.r * 0.5) { o.alive = false; this.events.push({ type: 'bop', x: o.x + H, y: o.y + H }); p.ysp = input.jump ? -P.jump : -3.5 * S; }
        else if (Math.abs(dx) < P.r + 4 * S && Math.abs(dy) < P.r + 4 * S) this._die('enemy');
      }
    }
  }
  _die(why) { this.p.dead = true; this.p.why = why; }
}
