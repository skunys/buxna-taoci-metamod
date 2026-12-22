# Buxna Taoci — plugins and modules, explained

This document lists every plugin and module in this repository.
It says what each one does in the game, how it hooks in, what the player sees, and what it adds.
It is based on the files in this repository, including the cap plugin source in `src/`.

## What is in the folder

The same files are copied in several places:

- `linux32/` and `linux64/` hold the same files, except for the cap plugin binary.
- `hostage_cap_mm/` holds a second copy of `linux32/`, `linux64/`, `windows/` and `dist/`. It is on disk only: `.gitignore` excludes it, so it is not in the git repository.
- `hostage_cap_mm.zip` is a packed copy of the `hostage_cap_mm/` folder. It has 119 files. It is also excluded from git.
- `AMXX druge verzije/` holds three older compiled builds of the same suite.
- `src/` holds the cap plugin source: `hostage_cap.cpp`, `hostage_cap.def`, `Makefile`, `BUILD.txt` and the build headers in `include/`.

Because of this, the folder has **one** AMXX plugin and **five** code parts inside it, plus one metamod plugin and one AMXX module. Each is listed once below, with all its copies.

## What is loaded, and in what order

There is **no** `plugins.ini`, `plugins.cfg` or `modules.ini` in this folder.
The install scripts write one line and print the others. The lines below come from `install.sh`, the READMEs and `UPUTSTVO-SR.md`.

### 1. Metamod — `cstrike/addons/metamod/plugins.ini`

The installer adds this line (load order in metamod is the file's line order):

```
linux addons/hostagecap/dlls/hostage_cap_mm_i386.so
```

Other builds:

```
linux addons/hostagecap/dlls/hostage_cap_mm_amd64.so     (linux64 only)
win32 addons/hostagecap/dlls/hostage_cap_mm.dll           (windows only)
```

The installer removes any old line that contains `hostagecap/dlls/hostage_cap_mm`, then appends the new line at the end.

### 2. AMXX modules — `cstrike/addons/amxmodx/configs/modules.ini`

```
reapi
```

The installer copies `reapi_amxx_i386.so`, but it does **not** edit `modules.ini`. It prints a warning if the `reapi` line is still commented out. The suite needs this line.

### 3. AMXX plugins — `cstrike/addons/amxmodx/configs/plugins.ini`

The installer does not edit this file. It prints this block:

```
;prometheus.amxx
;hp.amxx
;cs16_hostage_models.amxx
;cs16_hostage_editor.amxx
;cs16_round_flow.amxx
cs16_hostage_suite.amxx
```

The five old separate plugins must be off. The README says `prometheus.amxx` and the suite must not run together, because they write the same fields on the hostages.

---

## Plugin 1 — `cs16_hostage_suite.amxx` (Hostage Suite 1.0)

Files:

- `linux32/addons/amxmodx/plugins/cs16_hostage_suite.amxx` — 34324 bytes (same file in `linux64/` and in both `hostage_cap_mm/` copies)
- `linux32/addons/amxmodx/scripting/cs16_hostage_suite.sma` — 2534 bytes
- Older builds: `AMXX druge verzije/cs16_hostage_suite-18.amxx` — 33222 bytes, `cs16_hostage_suite-19.amxx` — 33775 bytes, `cs16_hostage_suite-110.amxx` — 36137 bytes

**What it does.** It is one plugin that joins five old plugins into one file.
The five parts are sections 1.1 to 1.5 below.
A tool, `tools/build_hostage_suite.mjs`, generates the `.sma` from five old source files. Each part is copied into `scripting/cs16_hostage/*.inc` with a name prefix.
The `.sma` calls the `*_plugin_init`, `*_plugin_cfg` and `*_plugin_precache` functions of each part, in this order: `prom_`, `prot_`, `mdl_`, `ed_`, `rf_`.
`plugin_init` calls `register_plugin("Hostage Suite", "1.0", "skuny")`.

**Why it was merged (from the code comments).** The old plugins kept their own state in the same fields on each hostage (`pev_iuser1..4`, `pev_fuser1..2`). Each plugin read the fields written by another plugin. In one plugin the state lives in shared variables instead.

**What the player sees.** Depends on the part: hostage models, hostage behaviour, no damage to hostages, round time bonus. See below.

### 1.1 Hostage AI (part prefix `prom_`, from `prometheus.sma`)

File: `linux32/addons/amxmodx/scripting/cs16_hostage/prom_ai.inc` — 25750 bytes (comment says version 0.14)

**What it does.** It makes hostages act like a player who follows the rescuing CT.
It makes the hostage:

- open a `func_door` that is between the hostage and its leader,
- duck when the leader ducks, and stand up when there is room above,
- climb `func_ladder` entities to reach a leader above it,
- jump a short moment after the leader jumps,
- take fall damage, and charge the leader money for it.

**How it hooks in.**

- `RegisterHam(Ham_Think, "hostage_entity", "prom_fw_ham_think", 0)` — runs the AI on every hostage think.
- `RegisterHam(Ham_Touch, "hostage_entity", "prom_fw_ham_touch", 1)` — post hook, remembers who touched the hostage last (for fall penalties).
- `RegisterHam(Ham_Player_Jump, "player", "prom_fw_ham_player_jump", 1)` — post hook, saves the time a player jumped.
- `register_forward(FM_AddToFullPack, "prom_fw_addtofullpack", 1)` — on send to client, forces the old kneel animation (sequence 126 for hostage model, 127 for scientist model) while the hostage ducks.
- At `plugin_init` it finds all `func_ladder` entities and stores their box and facing direction. To find the facing direction it makes temporary `func_wall` copies of each `func_illusionary` entity, traces to each side, removes the copies, and keeps the side with the closest wall.
- It uses `cs_get_hostage_foll(ent)` to find the hostage's leader.
- It uses `pev_iuser1..4` and `pev_fuser1..2` on the hostage as storage.
- If the game mod is not `cstrike`, it logs a message and calls `pause("ad")`.
- If the map has no `hostage_entity` at plugin start, it stops setting up.

**What the player sees.**

- A hostage walks up ladders and ducks under low ceilings behind a CT.
- A hostage opens closed, unlocked doors between it and the CT.
- If a hostage falls hard, a CT gets a "Injured hostage" or "Killed hostage" message, and the CT loses money.
- If a hostage dies from a fall, the game logs "Killed_A_Hostage" and adds to the player's hostage kill count. With `mp_hostagepenalty` set, the player can be kicked when the count reaches the limit.
- The money amount and the damage amount come from formulas in the code. The exact feel in play was not checked here.

**Commands added.** None.
**Cvars added.**

- `prometheus` — server info var, value `0.14` (set at start).
- `hostage_can_duck` — default `1`
- `hostage_climb_speed` — default `256.0`
- `hostage_directional_ladders` — default `1`
- `hostage_fall_damage` — default `1.0`
- `hostage_fall_penalty` — default `1`
- `hostage_use_door_distance` — default `64.0`
- `hostage_jump_delay` — default `0.25`
- `hostage_jump_speed` — default `256.0`

### 1.2 Hostage protection (part prefix `prot_`, from `hostage_protection.sma`)

File: `linux32/addons/amxmodx/scripting/cs16_hostage/protection.inc` — 6252 bytes (version 1.8, author HamletEagle)

**What it does.** Hostages take no damage at all, from any player.
Both damage hooks simply return `HAM_SUPERCEDE`, so the damage never happens.

**How it hooks in.**

- `RegisterHam(Ham_TraceAttack, "hostage_entity", "prot_CHostage_TraceAttack", false)` — cancels the bullet trace hit.
- `RegisterHam(Ham_TakeDamage, "hostage_entity", "prot_CHostage_TakeDamage", false)` — cancels the damage.
- `register_event("HLTV", ..., "a", "1=0", "2=0")` — on new round, turns the trace-attack hook off when `hp_showblood` is `1`, and on when it is `0`.
- A 2-second task after start checks the map for `func_hostage_rescue`, `info_hostage_rescue`, `hostage_entity` or `monster_entity`. If none is found, it logs "Hostage Protection paused" and disables its two hooks. It does not pause the whole suite.
- It checks if `amxbans_core.amxx` is loaded at config time. This only matters for the old punishment code.

**What the player sees.** Bullets and damage do nothing to a hostage. A shot on a hostage gives no blood effect while `hp_showblood` is `0`. The old punishment code (slap, slay, ban, money loss) exists in the file but nothing calls it now.

**Commands added.** None.
**Cvars added.** All are registered but the protection no longer reads most of them:

- `hp_slap_value` — default `25`
- `hp_ban_time` — default `10`
- `hp_punishment` — default `0`
- `hp_showblood` — default `0` (still used)
- `hp_blockteam` — default `b`
- The plugin also loads the language file `hostage_protection.txt`.

### 1.3 Hostage models (part prefix `mdl_`, from `cs16_hostage_models.sma`)

File: `linux32/addons/amxmodx/scripting/cs16_hostage/models.inc` — 20070 bytes
Model files: `models/3dm_hossie01.mdl` to `04.mdl` — 178500, 161760, 178500 and 161760 bytes

**What it does.** It puts the four `3dm_hossie` models on the hostages, one after another (hostage 1 gets model 1, hostage 2 model 2, and so on).
While a hostage is ducked, it plays the model's own crouch animation (`crouchstand` by default) and moves the frames by hand, because the engine does not move the frames of a hostage that stands still.
It remembers the model the map gave each hostage, so `amx_hostage_model 0` can put it back.

**How it hooks in.**

- `mdl_plugin_precache` reads the model list from `hm_models`, precaches each file, then reads the model file to precache any skin `.bmp` that is stored outside the `.mdl`. A missing file is logged and skipped, so it does not stop the map load.
- `RegisterHam(Ham_Spawn, "hostage_entity", "mdl_on_hostage_spawn", 1)` — post hook, gives a hostage its model when it spawns.
- `RegisterHam(Ham_Think, "hostage_entity", "mdl_on_hostage_think_post", 1)` — post hook, puts the crouch sequence back after the game's own hostage think sets the animation.
- A repeating task every 0.2 s (`set_task(..., "b")`) finds every `hostage_entity` and applies the model and the crouch pose.
- It reads `pev_maxs` (height under 50.0) to know when a hostage is ducking.

**What the player sees.** Hostages look like the four `3dm_hossie` models. A ducked hostage shows the crouch animation. The README and the guide note say these models are the "bikini" models.

**Commands added.** All use `ADMIN_RCON` access:

- `amx_hostage_models` — print every hostage model, its duck and idle sequence numbers, and each hostage on the map.
- `amx_hostage_model <1|0>` — `1` turns the models on, `0` puts the map's own model back.
- `amx_hostage_ducktest [seconds]` — force the duck pose on every hostage for the given time (default 15 seconds).

All three are registered as player commands and as server commands (console/rcon).

**Cvars added.**

- `hm_enable` — default `1`
- `hm_models` — default `models/3dm_hossie01.mdl models/3dm_hossie02.mdl models/3dm_hossie03.mdl models/3dm_hossie04.mdl`
- `hm_duck_seq` — default `crouchstand`
- `hm_duck_pose` — default `1`

### 1.4 Hostage editor (part prefix `ed_`, from `cs16_hostage_editor.sma`)

Files:

- `linux32/addons/amxmodx/scripting/cs16_hostage/editor.inc` — 32280 bytes
- `linux32/addons/amxmodx/scripting/cs16_hostage_editor.sma` — 31824 bytes (the old standalone source; the tool renames its functions with the `ed_` prefix to make `editor.inc`)

**What it does.** It saves the hostage positions of a map to a file and moves hostages back to those positions.
It reads and writes `addons/amxmodx/configs/hostages/<map>.cfg`, one point per line as `x y z yaw`.

What it does with that file:

- At map load it waits 2 seconds, then moves the map's own hostages to the saved points. The game puts hostages back on the map's own points every round, so it does this again 1 second after each round start.
- If a hostage map has no `.cfg` yet, it writes one from the map's own hostages. A map with no hostages gets no file.
- An empty file is ignored, so the map keeps its own hostages.
- It only moves hostages at map load and round start. It does not create hostages there; the guide says the metamod cap plugin creates the missing ones.
- `amx_hostage_save` writes the current positions of all hostages to the file.
- `amx_hostage_move` moves a hostage to the place of the player who runs it.
- `amx_hostage_unsave <n>` removes one saved point from the file.

**How it hooks in.**

- `RegisterHam(Ham_Think, "hostage_entity", "ed_on_hostage_think", 0)` — for hostages this plugin created at run time, it cancels the think. Such a hostage has no hostage-manager slot, and its think crashed the server. The map's own hostages are left alone.
- `register_logevent("ed_on_round_start", 2, "1=Round_Start")` — puts the saved set back at each round start.
- `set_task(2.0, "ed_restore_saved", ...)` at config time, and `set_task(1.0, "ed_reapply_saved", ...)` at round start.
- It finds hostages with `EngFunc_FindEntityByString` for classname `hostage_entity`, and aims with `EngFunc_TraceLine` from the player's eyes.
- At precache it precaches `models/hostage.mdl`, `models/scientist.mdl` and the sounds `hostage/hos1.wav` to `hos5.wav`.

**What the player sees.** Hostages stand at the saved points in each round. A player with the right access gets chat messages like `[hostage] saved 3 hostages for cs_bikini`.

**Commands added.** All use `ADMIN_RCON` access. Each exists as a player command and as a server command (console/rcon), where the code registers both:

- `amx_hostage_count` — print the number of hostages on the map.
- `amx_hostage_move [entindex]` — move the hostage you look at (or the given entity) to your position. It needs a player.
- `amx_hostage_save` — save all hostages on the map to the file.
- `amx_hostage_load` — read the file and place hostages on its points now. It moves the map's own hostages first. It creates a hostage for a leftover point only up to the `hostage_cap_value` cap. Such a new hostage stands still, because its think is cancelled.
- `amx_hostage_reset` — delete the saved file.
- `amx_hostage_list` — print the saved points with numbers.
- `amx_hostage_unsave <n>` — delete saved point `n`.

Chat forms (`say`) are registered for these: `/hostage_count`, `/hostage_move`, `/hostage_save`, `/hostage_load`, `/hostage_reset`, `/hostage_list`, `/hostage_unsave <n>`.

**Code that is present but not registered.** `editor.inc` still has `ed_cmd_add`, `ed_cmd_del` and `ed_cmd_clear` functions, and the old `.sma` has `amx_hostage_add`, `amx_hostage_del` and `amx_hostage_clear`. None of these commands is registered in `plugin_init`. Comments say they were removed because a hostage made in the middle of a round stands still and cannot be rescued.

**Cvars added.** None.

### 1.5 Round flow (part prefix `rf_`, from `cs16_round_flow.sma`)

File: `linux32/addons/amxmodx/scripting/cs16_hostage/round_flow.inc` — 8104 bytes (version 2.3)

**What it does.** The first CT that uses a hostage adds 30 seconds to the round that is running.
The bonus is paid once per hostage. With `rf_once 1`, only the first hostage in the round pays.
`rf_max` limits how many seconds hostage use can add to one round. The admin command `amx_extend` is not limited by `rf_max`.
It adds time to the game's own round clock (`m_iRoundTime` and `m_iRoundTimeSecs`) and sends the new value to every player's HUD timer.

**How it hooks in.**

- `RegisterHam(Ham_Use, "hostage_entity", "rf_on_hostage_use", 1)` — post hook on the game's own hostage use (pressing +use at a hostage). The code comment says bots use the same path.
- `register_logevent("rf_on_round_start", 2, "1=Round_Start")` — clears the "already paid" list each round.
- It reads and writes the game rules members `m_iRoundTime`, `m_iRoundTimeSecs` and `m_fRoundStartTime` through ReAPI (`get_member_game` / `set_member_game`).
- It sends the `RoundTime` user message to each connected player, and sends it again 0.2 s later.
- The plugin reads the map file only through ReAPI functions. It includes `<reapi>` and `<reapi_gamedll>`.
- The `reapi.inc` header has `#pragma reqlib reapi`. This tells AMXX that the plugin needs the `reapi` module.
- The cap plugin does not use ReAPI at all (see Plugin 2). Only this part uses it.

**What the player sees.** When a CT uses a hostage, a message in the middle of the screen shows "Hostage taken - +30 s (old time -> new time)". The HUD round timer jumps to the new value. `amx_extend 60` shows "Round extended by 60 s" in the middle of the screen.

**Commands added.** `ADMIN_RCON` access, player command and server command:

- `amx_extend <seconds>` — add seconds to the round that is running now.

**Cvars added.**

- `rf_enable` — default `1`
- `rf_extend` — default `30`
- `rf_once` — default `0`
- `rf_max` — default `120`

---

## Plugin 2 — `hostage_cap` (metamod plugin, name "Buxna Taoci Metamod" v1.5)

Files:

- `linux32/addons/hostagecap/dlls/hostage_cap_mm_i386.so` — 70312 bytes
- `linux64/addons/hostagecap/dlls/hostage_cap_mm_amd64.so` — 79904 bytes
- `windows/addons/hostagecap/dlls/hostage_cap_mm.dll` — 285696 bytes

Source files:

- `src/hostage_cap.cpp` — 38896 bytes (the whole plugin)
- `src/hostage_cap.def` — 124 bytes (Windows export list)
- `src/Makefile` — 1100 bytes (Linux build)
- `src/BUILD.txt` — 2640 bytes (build notes)
- `src/include/metamod/` and `src/include/hlsdk/` — build headers

The details below come from the source code in `src/hostage_cap.cpp`.

**What it does.** It sets a maximum number of hostages on a map (the "cap"), and fills the map up to the cap from the saved set in `addons/amxmodx/configs/hostages/<map>.cfg`.
It works on the running server. It does not change the `.bsp` map file.

- **Cap:** when the game is about to spawn a hostage above the cap, the plugin stops that spawn and removes the entity.
- **Fill:** when the map has fewer hostages than the cap and the saved file has more points, it creates the missing hostages at those points through the game library's own spawn function.
- **Live edit:** it has commands to add, move, delete, save, load and reset hostages on the running server.
- It writes the cap to the var `hostage_cap_value`, which the AMXX editor part reads. That part then never creates more hostages than the cap.

**How it hooks in.** It is a metamod plugin. It asks for metamod interface `5:13` (`META_INTERFACE_VERSION`). It exports `Meta_Query`, `Meta_Attach`, `Meta_Detach`, `Meta_Init` and `GiveFnptrsToDll`.
`Meta_Attach` gives metamod `GetEntityAPI`. `GetEntityAPI` and `GetEntityAPI2` fill only two functions: `pfnSpawn` and `pfnServerActivate`. All other game functions fall through to the real game library.
It gets the engine functions through `GiveFnptrsToDll`. It sets up its cvars and server commands in `RegisterEngineBits()`. That function runs in `GiveFnptrsToDll` as soon as the engine table exists, and again at the start of the hooks. The hostage count comes from the edict list that `pfnServerActivate` hands over, not from `pfnFindEntityByString`: the code says that search returns wrong entities and has no end on this engine.

**What the player sees.** A map with more hostages than the cap has only the cap number of hostages. Missing hostages appear at the saved points when the map loads. Hostages that the plugin creates at map load walk and can be rescued like the map's own hostages. A hostage added or created in the middle of a round stands still and cannot be rescued; its saved point is used at the next map load.

**Console commands.** All are server console commands. The code registers them with `pfnAddServerCommand` in `RegisterEngineBits()`.

- `hostage_status` — print map, cap, hostages in the world, saved points.
- `hostage_cap [n]` — show the cap, or set it (default 2, range 1..32). It is a command, not a cvar, because the engine refuses a command with the same name as a var. It applies at the next map load.
- `hostage_cap_value <n>` — the same cap as a plain var, for `server.cfg` and for the AMXX suite.
- `hostage_cap_debug <0|1>` — default `0`; `1` logs every spawn the hook sees.
- `hostage_add` — create one hostage where you stand, now. With one human player in the server it uses that player; with none or more than one it asks you to name the player.
- `hostage_add <x> <y> <z> [yaw]` — create one at a point.
- `hostage_add <player>` — create one where a player stands.
- `hostage_del <n> | <player>` — take a hostage out of play. It makes the hostage invisible, non-solid and not targetable, moves it far below the map, and removes its saved point. It does not free the entity, because that crashed the server.
- `hostage_move <n> <player>` — move hostage `n` to a player's place.
- `hostage_move <n> <x> <y> <z> [yaw]` — move hostage `n` to a point.
- `hostage_save` — write `<map>.cfg` from the world.
- `hostage_load` — read `<map>.cfg` again (applies at the next map load).
- `hostage_reset` — delete `<map>.cfg`.

A `<player>` is `#<userid>` or part of the player name, ignoring case. The engine does not accept quotes in commands, so a name with a space needs `#<userid>`.

**Cvars added.** Both are registered with `pfnCVarRegister`.

- `hostage_cap_value` — default `2`, flags `FCVAR_SERVER | FCVAR_EXTDLL`. This is the cap as a var. `hostage_cap <n>` writes this var too. A value already in `server.cfg` is read at map load and wins over the default.
- `hostage_cap_debug` — default `0`, flags `FCVAR_EXTDLL`. `1` logs every spawn the hook sees.

---

## Module 3 — `reapi` (ReAPI 5.29)

Files:

- `linux32/addons/amxmodx/modules/reapi_amxx_i386.so` — 569620 bytes (same file in `linux64/` and in both `hostage_cap_mm/` copies)
- Headers in `linux32/addons/amxmodx/scripting/include/`:
  - `reapi.inc` — 7793 bytes
  - `reapi_engine.inc` — 16958 bytes
  - `reapi_engine_const.inc` — 41117 bytes
  - `reapi_gamedll.inc` — 44904 bytes
  - `reapi_gamedll_const.inc` — 162769 bytes
  - `reapi_rechecker.inc` — 1727 bytes
  - `reapi_reunion.inc` — 1159 bytes
  - `reapi_version.inc` — 203 bytes (version 5.29, build 529359)
  - `reapi_vtc.inc` — 1370 bytes
  - `cssdk_const.inc` — 51947 bytes

**What it does.** ReAPI is an AMXX module. It gives AMXX plugins a way to read and change game library and engine data, and to hook game functions.
In this folder, the suite uses it in one place: the round flow reads and sets the round clock members `m_iRoundTime`, `m_iRoundTimeSecs` and `m_fRoundStartTime`.

**How it loads.** In `addons/amxmodx/configs/modules.ini` the line `reapi` must be uncommented. The plugin headers also carry `#pragma reqlib reapi`, so a plugin built with them asks AMXX for this module at load time.

**What the player sees.** Nothing directly. It makes the round time bonus work.

**32-bit and 64-bit.** The only Linux ReAPI file here is `reapi_amxx_i386.so` (32-bit). The README says no 64-bit Linux ReAPI build exists from upstream or in this project. A 64-bit AMXX looks for `reapi_amxx_amd64.so`, so in `linux64/` this file is not used.

**Commands and cvars added.** None by this project. Any that ReAPI itself adds are not shown in this folder.

---

## Data files that are not plugins

- `addons/amxmodx/configs/hostages/*.cfg` — saved hostage points for `cs_assault`, `cs_assault_upc`, `cs_bikini`, `cs_cock`, `cs_havana`, `cs_italy`, `cs_office` and `cs_rio`.
- `addons/amxmodx/configs/hostages/hostage_count.cfg` — a number that the map tool `tools/hostage_count*.mjs` reads. It is not read by any AMXX plugin here.
- `tools/*.mjs` — Node scripts for the machine that holds the maps. They are not loaded by the server.
- `models/3dm_hossie01..04.mdl` — models used by the model part of the suite.

## Old builds in `AMXX druge verzije/`

These are three compiled `.amxx` files of the same Hostage Suite:

- `cs16_hostage_suite-18.amxx` — 33222 bytes, built for AMXX 1.8.1
- `cs16_hostage_suite-19.amxx` — 33775 bytes, built for AMXX 1.9.0
- `cs16_hostage_suite-110.amxx` — 36137 bytes, built for AMXX 1.10.0

The same three files, named with the full version, are in `G:\CS16\cs16-web-main\hostage buxna\builds\` (`cs16_hostage_suite-1.8.1.amxx`, `-1.9.0.amxx`, `-1.10.0.amxx`). This folder has no source for these older builds, so what each one differs in is not clear from the code.

## Notes on what is not clear from the code

- Whether the suite `.amxx` contains the same code as the `.sma` in `linux32/` was not checked by compiling or comparing. The `.amxx` is binary.
- The exact commands and cvars that ReAPI adds on its own are not visible in this folder.
- The Windows package in this repository holds only the cap plugin. A separate Windows AMXX package is in `G:\CS16\cs16-web-main\hostage buxna\` (suite `.amxx`, source, configs, models and tools). It is not in this repository.

## Check against `G:\CS16`

- `G:\CS16` is not a git repository. The git repository is `C:\Games\cs16\buxna modul\metamod suit 1,5`, with remote `https://github.com/skunys/buxna-taoci-metamod.git`.
- The `linux32`, `linux64`, `windows` and `AMXX druge verzije` folders in `G:\CS16\cs16-web-main\metamod suit 1,5` match the files in this repository.
- `G:\CS16\cs16-web-main\metamod suit 1,5\src\hostage_cap.cpp` is the same file as `src/hostage_cap.cpp` in this repository.
- `G:\CS16\cs16-web-main\hostage buxna\` holds the separate Windows AMXX package. Its `builds\` files match the three files in `AMXX druge verzije/`.
- The `cs16_hostage/editor.inc` in `G:\CS16\cs16-web-main\hostage buxna\2 - scripting\` is an older copy. The copy in this repository is newer: it leaves hostage creation at map load to the cap plugin.

## Where this document is saved

`docs/buxna-plugins-explained.md`

## Plugins and modules covered, with file sizes

| Name | Type | Main file | Size |
|---|---|---|---|
| Hostage Suite 1.0 (`cs16_hostage_suite.amxx`) | AMXX plugin | `linux32/addons/amxmodx/plugins/cs16_hostage_suite.amxx` | 34324 B |
| — Hostage AI (`prom_ai.inc`) | part of suite | `linux32/addons/amxmodx/scripting/cs16_hostage/prom_ai.inc` | 25750 B |
| — Hostage Protection (`protection.inc`) | part of suite | `linux32/addons/amxmodx/scripting/cs16_hostage/protection.inc` | 6252 B |
| — Hostage Models (`models.inc`) | part of suite | `linux32/addons/amxmodx/scripting/cs16_hostage/models.inc` | 20070 B |
| — Hostage Editor (`editor.inc`) | part of suite | `linux32/addons/amxmodx/scripting/cs16_hostage/editor.inc` | 32280 B |
| — Round Flow (`round_flow.inc`) | part of suite | `linux32/addons/amxmodx/scripting/cs16_hostage/round_flow.inc` | 8104 B |
| Hostage Editor 1.3 (old standalone source) | AMXX source | `linux32/addons/amxmodx/scripting/cs16_hostage_editor.sma` | 31824 B |
| Hostage Suite (old build, AMXX 1.8) | AMXX plugin | `AMXX druge verzije/cs16_hostage_suite-18.amxx` | 33222 B |
| Hostage Suite (old build, AMXX 1.9) | AMXX plugin | `AMXX druge verzije/cs16_hostage_suite-19.amxx` | 33775 B |
| Hostage Suite (old build, AMXX 1.10) | AMXX plugin | `AMXX druge verzije/cs16_hostage_suite-110.amxx` | 36137 B |
| Buxna Taoci Metamod v1.5, Linux 32-bit | Metamod plugin | `linux32/addons/hostagecap/dlls/hostage_cap_mm_i386.so` | 70312 B |
| Buxna Taoci Metamod v1.5, Linux 64-bit | Metamod plugin | `linux64/addons/hostagecap/dlls/hostage_cap_mm_amd64.so` | 79904 B |
| Buxna Taoci Metamod v1.5, Windows | Metamod plugin | `windows/addons/hostagecap/dlls/hostage_cap_mm.dll` | 285696 B |
| ReAPI 5.29 | AMXX module | `linux32/addons/amxmodx/modules/reapi_amxx_i386.so` | 569620 B |
| Buxna Taoci Metamod v1.5 source | C++ source | `src/hostage_cap.cpp` | 38896 B |
| Buxna Taoci Metamod v1.5 Windows export list | source file | `src/hostage_cap.def` | 124 B |
| Buxna Taoci Metamod v1.5 build makefile | build file | `src/Makefile` | 1100 B |
| Buxna Taoci Metamod v1.5 build notes | build file | `src/BUILD.txt` | 2640 B |
