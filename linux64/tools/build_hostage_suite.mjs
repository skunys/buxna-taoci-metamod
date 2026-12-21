#!/usr/bin/env node
/**
 * Build the one hostage plugin from the four separate sources.
 *
 * The server used to load four AMXX plugins that all touch hostage_entity:
 *
 *   prometheus.amxx            hostage AI (ladders, ducking, doors, jump, fall damage)
 *   hp.amxx                    hostage protection (damage limits, kill penalties)
 *   cs16_hostage_models.amxx   skin assignment for the bikini models
 *   cs16_hostage_editor.amxx   add / move / save hostages
 *
 * They cannot share entity state safely: Prometheus keeps its own bookkeeping in
 * pev_iuser1..4 and pev_fuser1..2 on the very entities the editor and the models plugin
 * also wrote to, so a value written by one was read as something else by another. This
 * script folds the four files into addons/amxmodx/scripting/cs16_hostage/*.inc and one
 * cs16_hostage_suite.sma, renaming each subsystem's functions with a prefix so they can
 * live in one compilation unit.
 *
 *   node tools/build_hostage_suite.mjs
 *
 * Generated files are written, not hand-edited: change the source plugin and re-run this.
 */
import fs from 'node:fs';
import path from 'node:path';

const scripting = path.join(
  import.meta.dirname, '..', 'game', 'cstrike', 'addons', 'amxmodx', 'scripting',
);
const outDir = path.join(scripting, 'cs16_hostage');

const parts = [
  { file: 'prometheus.sma', inc: 'prom_ai.inc', prefix: 'prom' },
  { file: 'hostage_protection.sma', inc: 'protection.inc', prefix: 'prot' },
  { file: 'cs16_hostage_models.sma', inc: 'models.inc', prefix: 'mdl' },
  { file: 'cs16_hostage_editor.sma', inc: 'editor.inc', prefix: 'ed' },
  { file: 'cs16_round_flow.sma', inc: 'round_flow.inc', prefix: 'rf' },
];

// entry points AMXX calls by name: only one plugin may define them
const ENTRY = new Set([
  'plugin_init', 'plugin_cfg', 'plugin_precache', 'plugin_end', 'plugin_natives',
  'plugin_pause', 'plugin_unpause', 'plugin_log', 'client_putinserver',
  'client_disconnect', 'client_command', 'client_PreThink', 'client_PostThink',
]);

const isIdent = (s) => /^[A-Za-z_][A-Za-z0-9_]*$/.test(s) && !/^Float$/.test(s);

/**
 * Every function this file defines, in AMXX's `[public] [tag:]name(args)` shapes. A call
 * statement like `pev(ent, pev_origin, origin)` also starts at column zero and looks the
 * same, so a definition additionally has to open its body on the next non-empty line.
 */
function definedFunctions(src) {
  const names = new Set();
  const re = /^[ \t]*(?:public[ \t]+)?(?:stock[ \t]+)?(?:[A-Za-z_][A-Za-z0-9_]*[ \t]*:)?[ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*\(/;
  const skip = new Set([
    'if', 'for', 'while', 'switch', 'return', 'sizeof', 'new', 'case', 'else', 'do',
  ]);

  const lines = src.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const m = re.exec(lines[i]);
    if (!m) continue;

    const name = m[1];
    if (skip.has(name) || !isIdent(name)) continue;

    // a prototype ends in ';' and a call statement does too - neither opens a body
    if (lines[i].trimEnd().endsWith(';')) continue;

    let j = i + 1;
    while (j < lines.length && lines[j].trim() === '') j++;
    if (j < lines.length && lines[j].trim().startsWith('{')) names.add(name);
  }
  return names;
}

/** Remove the include lines: the suite's main file includes the libraries once. */
function stripIncludes(src) {
  return src.replace(/^[ \t]*#include[ \t]+<[^>]+>[ \t]*\r?\n/gm, '');
}

/**
 * Rename a defined symbol: identifiers outside string literals, plus string literals that
 * are nothing but the symbol's name. AMXX keeps callback names as strings (register_clcmd's
 * handler, set_task's function), so those have to follow the rename - but a symbol's name
 * can also appear inside an ordinary string, and renaming that corrupts it: "hostages/" +
 * "hostage_count.cfg" came out as "ed_hostage_count.cfg" once and the plugin looked for a
 * config file that does not exist. Only a literal that is exactly the name is treated as a
 * callback reference.
 */
function renameAll(src, name, newName) {
  let out = src.replace(new RegExp(`"${name}"`, 'g'), `"${newName}"`);

  let result = '';
  let inString = false;
  for (let i = 0; i < out.length; i++) {
    const ch = out[i];

    // comments keep the original names: a file path in a comment is documentation, not a
    // symbol, and renaming it once produced "configs/hostages/ed_hostage_count.cfg"
    if (!inString && ch === '/' && out[i + 1] === '/') {
      const end = out.indexOf('\n', i);
      const stop = end === -1 ? out.length : end;
      result += out.slice(i, stop);
      i = stop - 1;
      continue;
    }

    if (!inString && ch === '/' && out[i + 1] === '*') {
      const end = out.indexOf('*/', i + 2);
      const stop = end === -1 ? out.length : end + 2;
      result += out.slice(i, stop);
      i = stop - 1;
      continue;
    }

    if (ch === '"') {
      inString = !inString;
      result += ch;
      continue;
    }

    if (inString || !/[A-Za-z_]/.test(ch)) {
      result += ch;
      continue;
    }

    let j = i;
    while (j < out.length && /[A-Za-z0-9_]/.test(out[j])) j++;
    const token = out.slice(i, j);
    result += token === name ? newName : token;
    i = j - 1;
  }

  return result;
}

/**
 * Top-level globals this file declares (`new g_enable, Float:g_time[3];` at column zero).
 * They collide just as badly as functions: two subsystems sharing `g_enable` means one
 * subsystem's cvar handle overwrites the other's, and every get_pcvar_num on it fails with
 * "run time error 10" at the first round. Locals inside functions are indented and stay.
 */
function definedGlobals(src) {
  const names = new Set();
  const re = /^new[ \t]+([^;]+);/gm;
  let m;
  while ((m = re.exec(src))) {
    for (const piece of splitTopLevel(m[1])) {
      const token = piece
        .replace(/\[[^\]]*\]/g, '')
        .replace(/^[ \t]*(?:[A-Za-z_][A-Za-z0-9_]*[ \t]*:)?[ \t]*/, '')
        .trim();
      // a declaration may carry an initialiser: `new x = register_cvar(...)`
      const name = token.split(/[ \t=]/)[0];
      if (isIdent(name)) names.add(name);
    }
  }
  return names;
}

/** Split a declaration list on the commas that separate its variables, not on the ones
 *  inside a call or a string: `new a, g_b = register_cvar("x", "y")` is two globals. */
function splitTopLevel(text) {
  const out = [];
  let depth = 0;
  let inString = false;
  let start = 0;

  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (inString) {
      if (ch === '\\') i++;
      else if (ch === '"') inString = false;
      continue;
    }
    if (ch === '"') inString = true;
    else if (ch === '(' || ch === '[' || ch === '{') depth++;
    else if (ch === ')' || ch === ']' || ch === '}') depth--;
    else if (ch === ',' && depth === 0) {
      out.push(text.slice(start, i));
      start = i + 1;
    }
  }
  out.push(text.slice(start));
  return out;
}

/** The macros this file defines (PLUGIN, VERSION, TASK_*, ...) - they would collide too. */
function definedMacros(src) {
  const names = new Set();
  const re = /^[ \t]*#define[ \t]+([A-Za-z_][A-Za-z0-9_]*)/gm;
  let m;
  while ((m = re.exec(src))) {
    if (!m[1].startsWith('_')) names.add(m[1]);
  }
  return names;
}

fs.mkdirSync(outDir, { recursive: true });

const report = [];

for (const part of parts) {
  const srcPath = path.join(scripting, part.file);
  if (!fs.existsSync(srcPath)) {
    console.error(`missing source: ${srcPath}`);
    process.exit(1);
  }

  let src = fs.readFileSync(srcPath, 'utf8').replace(/\r\n/g, '\n');
  src = stripIncludes(src);
  // one plugin, one name: the suite registers itself once, in its own plugin_init
  // NB: only spaces/tabs may be eaten after the call. Eating the newline glues the next
  // statement onto this comment line, which silently dropped `g_cvarEnable = register_cvar()`
  // and turned every get_pcvar_num() on it into an invalid-pointer flood at round start.
  src = src.replace(
    /register_plugin[ \t\r\n]*\((?:[^()]|\([^()]*\))*\)[ \t]*;?/g,
    '// register_plugin: done once by cs16_hostage_suite.sma\n',
  );

  const names = definedFunctions(src);
  for (const global of definedGlobals(src)) names.add(global);
  for (const macro of definedMacros(src)) names.add(macro);

  let renamed = 0;
  for (const name of names) {
    const newName = `${part.prefix}_${name}`;
    const before = src;
    src = renameAll(src, name, newName);
    if (before !== src) renamed++;
  }

  // the suite calls these from its own plugin_init and friends
  const entryPoints = [];
  for (const entry of ENTRY) {
    if (new RegExp(`\\b${part.prefix}_${entry}\\b`).test(src)) entryPoints.push(entry);
  }

  const header =
    `// GENERATED by native/tools/build_hostage_suite.mjs from ${part.file} - do not edit.\n` +
    `// Part of cs16_hostage_suite.amxx (prefix "${part.prefix}_").\n\n`;

  fs.writeFileSync(path.join(outDir, part.inc), header + src);
  report.push({ part, names: names.size, renamed, entryPoints });
  console.log(
    `${part.file} -> ${part.inc}: ${names.size} functions renamed, ` +
      `entry points: ${entryPoints.map((e) => `${part.prefix}_${e}`).join(', ') || 'none'}`,
  );
}

// ---------------------------------------------------------------------------
// the main file: one plugin_init that starts every subsystem, in the old load order
// ---------------------------------------------------------------------------

const order = parts.map((p) => p.prefix);
const calls = (entry) =>
  report
    .filter((r) => order.includes(r.part.prefix) && r.entryPoints.includes(entry))
    .map((r) => `    ${r.part.prefix}_${entry}();`)
    .join('\n');

const main = `// GENERATED by native/tools/build_hostage_suite.mjs - do not edit.
/**
 * Hostage Suite - everything the server does with hostages, in one plugin.
 *
 *   hostage AI        prom_*   (was prometheus.amxx: ladders, ducking, doors, jump, fall)
 *   protection        prot_*   (was hp.amxx: damage limits, kill penalties)
 *   models            mdl_*    (was cs16_hostage_models.amxx: bikini skins)
 *   placement/editing ed_*     (was cs16_hostage_editor.amxx: add, move, save)
 *   round time        rf_*     (was cs16_round_flow.amxx, ReAPI/ReGameDLL: the first CT to
 *                               touch a hostage buys the round +rf_extend seconds, capped
 *                               by rf_max; amx_extend is the manual tool)
 *
 * They used to be four plugins writing to the same pev_iuser slots on the same entities, so
 * each one read the other's values as its own state. In one compilation unit the state is
 * shared on purpose instead: Prometheus owns pev_iuser1..4 and pev_fuser1..2 on a hostage,
 * and the editor marks the hostages it created in \`g_ed_created\` (an entindex table), not
 * in an entity field.
 *
 * Load this and disable prometheus.amxx, hp.amxx, cs16_hostage_models.amxx,
 * cs16_hostage_editor.amxx and cs16_round_flow.amxx in plugins.ini.
 */
#include <amxmodx>
#include <amxmisc>
#include <engine>
#include <fakemeta>
#include <fakemeta_util>
#include <hamsandwich>
#include <fun>
#include <csx>
#include <cstrike>
#include <reapi>
#include <reapi_gamedll>

${parts.map((p) => `#include "cs16_hostage/${p.inc}"`).join('\n')}

public plugin_init()
{
    register_plugin("Hostage Suite", "1.0", "Buxna");
${calls('plugin_init')}
    return PLUGIN_CONTINUE
}

public plugin_cfg()
{
${calls('plugin_cfg')}
    return PLUGIN_CONTINUE
}

public plugin_precache()
{
${calls('plugin_precache')}
    return PLUGIN_CONTINUE
}

public plugin_end()
{
${calls('plugin_end')}
    return PLUGIN_CONTINUE
}
`;

fs.writeFileSync(path.join(scripting, 'cs16_hostage_suite.sma'), main);
console.log('wrote scripting/cs16_hostage_suite.sma');
