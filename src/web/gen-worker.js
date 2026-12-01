// Level generation off the main thread: a long level, played through twice by the bot to check
// it, takes a few seconds, and the demo keeps running meanwhile.
import { buildTileset } from '../tileset/tileset.js';
import { generateLevel } from '../level/generator.js';

const ts = buildTileset();
self.onmessage = (e) => self.postMessage({ id: e.data.id, level: generateLevel(ts, e.data.opts) });
