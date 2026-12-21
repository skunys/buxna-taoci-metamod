#!/usr/bin/env node
/**
 * Set how many hostages a map spawns, without editing the map in Hammer.
 *
 * GoldSrc has no Stripper:Source (that one is Source-engine only) and no stripper binary is
 * installed here, so the only reliable way to stop the engine from spawning a hostage is to
 * take it out of the map's entity lump. That is what this does: it rewrites lump 0 of the
 * .bsp, keeping the first N `hostage_entity` blocks and dropping the rest.
 *
 * The rewritten lump is padded with NULs to its original length, so every other lump keeps
 * its offset and the rest of the file is untouched. A map a client already has will fail the
 * CRC check and be downloaded again (sv_allowdownload 1), so tell players it changed.
 *
 *   node tools/hostage_count.mjs cs_bikini 2      # keep 2 hostages
 *   node tools/hostage_count.mjs cs_bikini        # only report what the map has
 *   node tools/hostage_count.mjs cs_bikini 4 --restore   # put the original .bsp back
 *   node tools/hostage_count.mjs cs_bikini --add "-1065.8 718.4 -415.9 160"   # add one
 *   node tools/hostage_count.mjs cs_bikini --from-config   # add the points the saved set has
 *
 * `--add` writes a real map hostage (a copy of a hostage_entity block with a new origin),
 * so the engine tracks it: it walks, follows a CT and can be rescued. A hostage created at
 * runtime by amx_hostage_add has no CHostageManager slot and has to stand still, because its
 * think crashes HLDS (see cs16_hostage_editor.sma), so this is the way to add a permanent
 * one. When the new entity lump is longer than the old one it is written at the end of the
 * file and the header points there; every other lump keeps its offset.
 *
 * `--from-config` reads configs/hostages/<map>.cfg and adds one hostage for every saved
 * point the map does not have yet, which is the one-step way to make a set placed in game
 * (amx_hostage_add + /hostage_save) real map hostages.
 *
 * The first run saves maps/<map>.bsp.bak next to the map; nothing is written twice from a
 * backup of a backup. `--restore` copies that .bak back, which returns the map to its
 * original hostage count.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// import.meta.dirname needs Node 20.11; older servers (and most Linux hlds boxes) use this
const here = import.meta.dirname ?? path.dirname(fileURLToPath(import.meta.url));

const BSP_VERSION = 30;
const LUMP_ENTITIES = 0;
const HEADER_LUMPS = 15;
const HEADER_SIZE = 4 + HEADER_LUMPS * 8;

const argv = process.argv.slice(2);
const flags = [];
const rest = [];
let addSpec = null;
for (let i = 0; i < argv.length; i++) {
  if (argv[i] === '--add') {
    addSpec = argv[++i];
    continue;
  }
  if (argv[i].startsWith('--')) flags.push(argv[i]);
  else rest.push(argv[i]);
}
const [mapArg, countArg] = rest;
if (!mapArg) {
  console.error('usage: node tools/hostage_count.mjs <map> [count] [--restore]');
  process.exit(2);
}

const mapsDir = path.join(here, '..', 'game', 'cstrike', 'maps');
const bspPath = path.join(mapsDir, `${mapArg}.bsp`);
const bakPath = `${bspPath}.bak`;

if (!fs.existsSync(bspPath)) {
  console.error(`no such map: ${bspPath}`);
  process.exit(1);
}

/** Split an entity lump into its `{ ... }` blocks, keeping the text between them.
 *  Braces inside a quoted key/value are skipped: a map whose entity has a value like
 *  "message" "{..." (cs_assault, cs_cock, cs_siege, ...) otherwise leaves the depth above 0
 *  and every block after it - the hostages included - is swallowed into one unclosed block. */
function splitEntities(text) {
  const blocks = [];
  let depth = 0;
  let start = 0;
  let quoted = false;

  for (let i = 0; i < text.length; i++) {
    const ch = text[i];

    if (quoted && ch === '\\') {
      i++;
      continue;
    }
    if (ch === '"') {
      quoted = !quoted;
      continue;
    }
    if (quoted) continue;

    if (ch === '{') {
      if (depth === 0) start = i;
      depth++;
    } else if (ch === '}') {
      depth--;
      if (depth === 0) blocks.push({ from: start, to: i + 1, text: text.slice(start, i + 1) });
    }
  }

  return blocks;
}

function classnameOf(block) {
  const m = block.match(/"classname"\s+"([^"]*)"/i);
  return m ? m[1].toLowerCase() : '';
}

if (flags.includes('--restore')) {
  if (!fs.existsSync(bakPath)) {
    console.error(`no backup to restore: ${bakPath}`);
    process.exit(1);
  }
  fs.copyFileSync(bakPath, bspPath);
  console.log(`restored ${path.basename(bspPath)} from its .bak`);
  process.exit(0);
}

const data = fs.readFileSync(bspPath);
const version = data.readInt32LE(0);
if (version !== BSP_VERSION) {
  console.error(`unexpected bsp version ${version} (expected ${BSP_VERSION})`);
  process.exit(1);
}

const lumpOffset = data.readInt32LE(4 + LUMP_ENTITIES * 8);
const lumpLength = data.readInt32LE(4 + LUMP_ENTITIES * 8 + 4);
const raw = data.subarray(lumpOffset, lumpOffset + lumpLength);
const text = raw.toString('latin1').replace(/\0+$/, '');

const blocks = splitEntities(text);
const hostages = blocks.filter((b) => classnameOf(b.text) === 'hostage_entity');

console.log(`${mapArg}: ${hostages.length} hostage_entity, ${blocks.length} entities in the lump`);

/** One hostage_entity block for a point, copied from an existing block of this map. */
function hostageBlock(x, y, z, yaw) {
  const template = hostages[hostages.length - 1];
  if (!template) return null;

  return template.text
    .replace(/("origin"\s+")[^"]*(")/i, `$1${x} ${y} ${z}$2`)
    .replace(/("angles"\s+")[^"]*(")/i, `$1${yaw === undefined ? '0 0 0' : `0 ${yaw} 0`}$2`);
}

/** Write an entity lump: in place while it still fits the old one, at the end of the file when it grew. */
function writeLump(newText) {
  const bytes = Buffer.from(`${newText}\0`, 'latin1');

  if (!fs.existsSync(bakPath)) {
    fs.copyFileSync(bspPath, bakPath);
    console.log(`backup: ${path.basename(bakPath)}`);
  }

  const headerOffset = 4 + LUMP_ENTITIES * 8;
  let patched;
  let offset;

  if (bytes.length <= lumpLength) {
    offset = lumpOffset;
    patched = Buffer.from(data);
    bytes.copy(patched, lumpOffset);
    patched.fill(0, lumpOffset + bytes.length, lumpOffset + lumpLength);
  } else {
    // the lump grew: park it at the end of the file, other lumps are untouched
    const pad = (4 - (data.length % 4)) % 4;
    offset = data.length + pad;
    patched = Buffer.concat([Buffer.from(data), Buffer.alloc(pad), bytes]);
  }

  patched.writeInt32LE(offset, headerOffset);
  patched.writeInt32LE(bytes.length, headerOffset + 4);
  fs.writeFileSync(bspPath, patched);
  return bytes.length;
}

if (addSpec !== null) {
  const parts = addSpec.trim().split(/\s+/);
  if (parts.length < 3 || parts.some((p) => !Number.isFinite(Number(p)))) {
    console.error('--add needs "x y z [yaw]"');
    process.exit(2);
  }

  const [x, y, z, yaw] = parts;
  const block = hostageBlock(x, y, z, yaw);
  if (!block) {
    console.error('this map has no hostage_entity block to copy');
    process.exit(1);
  }

  const size = writeLump(`${text.replace(/\s+$/, '')}\n${block}\n`);
  console.log(
    `${mapArg}: added a hostage at ${x} ${y} ${z}` +
      `${yaw === undefined ? '' : ` yaw ${yaw}`} (${hostages.length + 1} now), lump ${size} bytes`,
  );
  console.log('changed maps must be downloaded again by clients (sv_allowdownload 1)');
  process.exit(0);
}

if (flags.includes('--from-config')) {
  const cfgPath = path.join(
    here,
    '..',
    'game',
    'cstrike',
    'addons',
    'amxmodx',
    'configs',
    'hostages',
    `${mapArg}.cfg`,
  );
  if (!fs.existsSync(cfgPath)) {
    console.error(`no saved set to add from: ${cfgPath}`);
    process.exit(1);
  }

  const points = fs
    .readFileSync(cfgPath, 'latin1')
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line && !line.startsWith(';') && !line.startsWith('//'))
    .map((line) => line.split(/\s+/))
    .filter((p) => p.length >= 3);

  if (points.length <= hostages.length) {
    console.log(
      `${mapArg}: ${hostages.length} map hostages, ${points.length} saved points - nothing to add`,
    );
    process.exit(0);
  }

  // a saved set is written in entity order, so its first points are the map's own hostages:
  // only the points past the map's hostage count become new entities
  let grown = text.replace(/\s+$/, '');
  for (let i = hostages.length; i < points.length; i++) {
    const block = hostageBlock(points[i][0], points[i][1], points[i][2], points[i][3]);
    if (!block) {
      console.error('this map has no hostage_entity block to copy');
      process.exit(1);
    }
    grown += `\n${block}`;
  }

  const size = writeLump(`${grown}\n`);
  console.log(
    `${mapArg}: added ${points.length - hostages.length} hostage(s) from ${points.length} saved ` +
      `point(s) (${points.length} now), lump ${size} bytes`,
  );
  console.log('changed maps must be downloaded again by clients (sv_allowdownload 1)');
  process.exit(0);
}

if (countArg === undefined) {
  hostages.forEach((b, i) => {
    const origin = b.text.match(/"origin"\s+"([^"]*)"/i);
    console.log(`  ${i + 1}. ${origin ? origin[1] : '(no origin)'}`);
  });
  process.exit(0);
}

const keep = Number.parseInt(countArg, 10);
if (!Number.isFinite(keep) || keep < 0) {
  console.error('count must be a number, 0 or more');
  process.exit(2);
}
if (keep === hostages.length) {
  console.log(`nothing to do: the map already has ${hostages.length}`);
  process.exit(0);
}
if (keep > hostages.length) {
  console.error(
    `this map only has ${hostages.length} hostage_entity; adding more needs an entity lump rewrite ` +
      'with a longer lump, which this tool does not do (use amx_hostage_add at runtime instead)',
  );
  process.exit(1);
}

const drop = new Set(hostages.slice(keep).map((b) => `${b.from}:${b.to}`));
let out = '';
let cursor = 0;
for (const b of blocks) {
  if (drop.has(`${b.from}:${b.to}`)) {
    out += text.slice(cursor, b.from).replace(/\s+$/, '\n');
    cursor = b.to;
  }
}
out += text.slice(cursor);
out = out.replace(/\n{3,}/g, '\n\n');

const bytes = Buffer.from(`${out}\0`, 'latin1');
if (bytes.length > lumpLength) {
  console.error(`new entity lump is ${bytes.length} bytes, lump is ${lumpLength}: not supported`);
  process.exit(1);
}

if (!fs.existsSync(bakPath)) {
  fs.copyFileSync(bspPath, bakPath);
  console.log(`backup: ${path.basename(bakPath)}`);
}

const patched = Buffer.from(data);
bytes.copy(patched, lumpOffset);
patched.fill(0, lumpOffset + bytes.length, lumpOffset + lumpLength);
fs.writeFileSync(bspPath, patched);

console.log(
  `${mapArg}: kept ${keep} of ${hostages.length} hostages ` +
    `(dropped ${hostages.length - keep}), lump ${bytes.length}/${lumpLength} bytes used`,
);
console.log('changed maps must be downloaded again by clients (sv_allowdownload 1)');
