#!/usr/bin/env node
/**
 * Set the hostage count for every hostage map from one config file.
 *
 *   configs/hostages/hostage_count.cfg   ->   count 2
 *
 * No map list: this scans maps/*.bsp, asks each one how many `hostage_entity` it has, and
 * hands the maps that have any to hostage_count.mjs, which edits the entity lump (and keeps
 * a single .bsp.bak per map). A map whose saved set (configs/hostages/<map>.cfg) has more
 * points than the cfg count keeps those points: the cfg sets the base count, and points
 * added in game are not silently thrown away by a later run of this tool. A map that has
 * fewer hostages than its saved set gets the missing ones written into the map.
 *
 *   node tools/hostage_count_all.mjs              apply the cfg
 *   node tools/hostage_count_all.mjs --dry-run    only print what would change
 *   node tools/hostage_count_all.mjs --restore    put every .bsp back from its .bak
 *
 * Run it with the game server stopped: the map is read from disk when it loads, and a
 * running server keeps the old one until the next changelevel anyway.
 */
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// import.meta.dirname needs Node 20.11; older servers (and most Linux hlds boxes) use this
const here = import.meta.dirname ?? path.dirname(fileURLToPath(import.meta.url));

const nativeDir = path.join(here, '..');
const mapsDir = path.join(nativeDir, 'game', 'cstrike', 'maps');
const cfgPath = path.join(
  nativeDir, 'game', 'cstrike', 'addons', 'amxmodx', 'configs', 'hostages', 'hostage_count.cfg',
);
const tool = path.join(nativeDir, 'tools', 'hostage_count.mjs');

const flags = new Set(process.argv.slice(2).filter((a) => a.startsWith('--')));
const dryRun = flags.has('--dry-run');
const restore = flags.has('--restore');

function runTool(args) {
  return execFileSync(process.execPath, [tool, ...args], { encoding: 'utf8' }).trim();
}

function hostageCountOf(map) {
  const out = runTool([map]);
  const m = out.match(/: (\d+) hostage_entity/);
  return m ? Number(m[1]) : 0;
}

/** How many points the map's saved set has, 0 when there is no file. */
function savedPointsOf(map) {
  const file = path.join(path.dirname(cfgPath), `${map}.cfg`);
  if (!fs.existsSync(file)) return 0;

  return fs
    .readFileSync(file, 'latin1')
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line && !line.startsWith(';') && !line.startsWith('//'))
    .filter((line) => line.split(/\s+/).length >= 3).length;
}

if (restore) {
  const maps = fs
    .readdirSync(mapsDir)
    .filter((f) => f.endsWith('.bsp') && fs.existsSync(path.join(mapsDir, `${f}.bak`)))
    .map((f) => f.replace(/\.bsp$/, ''));

  for (const map of maps) console.log(runTool([map, '--restore']));
  console.log(`${maps.length} map(s) restored from their .bak`);
  process.exit(0);
}

if (!fs.existsSync(cfgPath)) {
  console.error(`no config: ${cfgPath}`);
  process.exit(1);
}

const cfg = fs.readFileSync(cfgPath, 'utf8');
const wanted = [];
for (const line of cfg.split('\n')) {
  const text = line.replace(/\/\/.*$/, '').trim();
  if (!text) continue;
  const m = text.match(/^count\s+(\d+)$/i);
  if (m) wanted.push(Number(m[1]));
}

if (!wanted.length) {
  console.error(`no "count <n>" in ${cfgPath}`);
  process.exit(1);
}

const count = wanted[wanted.length - 1];
const maps = fs
  .readdirSync(mapsDir)
  .filter((f) => f.endsWith('.bsp'))
  .map((f) => f.replace(/\.bsp$/, ''))
  .sort();

console.log(`count ${count} (from ${path.relative(nativeDir, cfgPath)})`);

let changed = 0;
let failed = 0;
let skipped = 0;

for (const map of maps) {
  let have;
  try {
    have = hostageCountOf(map);
  } catch (err) {
    console.log(`${map}: skipped (${String(err.stderr || err.message).trim().split('\n')[0]})`);
    failed++;
    continue;
  }

  if (have === 0) continue;

  // the saved set wins when it has more points than the cfg: those were added on purpose
  const saved = savedPointsOf(map);
  const target = Math.max(count, saved);

  if (have === target) {
    skipped++;
    continue;
  }

  if (have < target) {
    if (!saved) {
      console.log(`${map}: has ${have}, cannot raise to ${target} (only map entities can be removed)`);
      skipped++;
      continue;
    }

    if (dryRun) {
      console.log(`${map}: would add ${target - have} from ${saved} saved point(s)`);
      changed++;
      continue;
    }

    console.log(runTool([map, '--from-config']).split('\n').slice(-2).join(' | '));
    changed++;
    continue;
  }

  if (dryRun) {
    console.log(`${map}: would keep ${target} of ${have}`);
    changed++;
    continue;
  }

  const out = runTool([map, String(target)]);
  console.log(out.split('\n').slice(-2).join(' | '));
  changed++;
}

console.log(
  `${changed} map(s) ${dryRun ? 'would change' : 'changed'}, ${skipped} already fine, ${failed} skipped`,
);
