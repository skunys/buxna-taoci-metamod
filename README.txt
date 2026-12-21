Buxna Taoci Metamod — hostage_cap (metamod plugin)
==================================================
Suit project: Buxna Taoci AMXX
Description shown by metamod:  Buxna Taoci Metamod

What it does
------------
Owns a map's hostage count at runtime, without touching the .bsp file and without
any external tool:

  CAP DOWN  when the engine is about to spawn a hostage_entity beyond the cap,
            the spawn is superceded and the entity removed, so the game's hostage
            manager only ever sees the allowed number.

  FILL UP   when the map has fewer hostages than the cap and a saved set exists
            in addons/amxmodx/configs/hostages/<map>.cfg, the missing hostages are
            created at the saved points through the game DLL's own pfnSpawn —
            the CHostage::Spawn path, i.e. the same path the map's own hostages
            take. No .bsp edit, no node, no server restart.

  LIVE EDIT add, move, delete, save, load and reset hostages from the server
            console, on the running server, mid-map.

Map filenames stay stock: clients do not redownload, and two servers running
different caps can still share the same map files.

Layout
------
One folder per engine build, each an addons/ overlay for cstrike/:

  windows/   the cap plugin only (the AMXX suite has its own Windows package)
               addons/hostagecap/dlls/hostage_cap_mm.dll          285696 B

  linux32/   the full package - cap plugin + AMXX hostage suite + ReAPI
               addons/hostagecap/dlls/hostage_cap_mm_i386.so       70312 B
               addons/amxmodx/plugins/cs16_hostage_suite.amxx      34324 B
               addons/amxmodx/modules/reapi_amxx_i386.so          569620 B
               addons/amxmodx/configs/hostages/*.cfg
               addons/amxmodx/scripting/  (rebuild sources + reapi .inc)
               models/3dm_hossie01..04.mdl
               tools/*.mjs                 (map machine only)

  linux64/   same as linux32/, with
               addons/hostagecap/dlls/hostage_cap_mm_amd64.so      79904 B

  src/       hostage_cap.cpp, hostage_cap.def, BUILD.txt

  UPUTSTVO-SR.md   the same guide in Serbian (install + every command)
  dist/            ready-made archives of the folders above (.tar.gz)
                     buxna-taoci-metamod-v1.5-linux32.tar.gz
                     buxna-taoci-metamod-v1.5-linux64.tar.gz
                     buxna-taoci-metamod-v1.5-windows.tar.gz
                     SHA256SUMS
                   Each archive holds one top-level folder with README.txt,
                   install.sh (mode 755), addons/, models/, tools/ and
                   UPUTSTVO-SR.md.

Pick by the engine binary, not by the OS: hlds_linux and ReHLDS are 32-bit, so
linux32/ is the normal choice.  All the suite files except the cap plugin are
architecture independent (.amxx is bytecode, .mdl is data), which is why both
Linux folders carry the same suite.

There is deliberately no per-distribution build: both Linux builds need only
libc.so.6 (GLIBC 2.0 / 2.2.5 up to 2.7), so they run on every glibc from 2.7 to
current (old CentOS/Debian included).

Cap
---
  hostage_cap [n]            show the cap, or set it (default 2, range 1..32)
  hostage_cap_value <n>      the same cap as a plain var, for server.cfg and for
                             the AMXX suite, which reads it so it never creates
                             past the cap (hostage_cap writes it too)
  hostage_cap_debug <0|1>    default 0; 1 logs every spawn the hook is given

hostage_cap is a console command, not a cvar: this engine refuses a command
whose name is already a var ("Cmd_AddMallocCommand: already defined as a var").
The cap is applied when a map's hostages spawn, so a change takes effect at the
next map load — where the hostages it creates also get the game DLL's hostage
manager and walk.  A hostage created mid-round never moves.

Console commands
----------------
All of these act on the running server: no restart, no map change, no node.

  hostage_status                        map, cap, hostages in the world, saved points
  hostage_cap [n]                       cap; applied at the next map load
  hostage_add                           create one where you stand, now (see below)
  hostage_add <x> <y> <z> [yaw]         create a hostage now, to look at and place
  hostage_add <player>                  create one where a player stands, now
  hostage_del <n> | <player>            take a hostage out of play for good
  hostage_move <n> <player>             move hostage n to a player's current place
  hostage_move <n> <x> <y> <z> [yaw]    move hostage n to a point
  hostage_save                          write <map>.cfg from the world
  hostage_load                          re-read <map>.cfg (applied at next map load)
  hostage_reset                         delete <map>.cfg

hostage_del cannot free a live CHostage: pfnRemoveEntity frees the edict while
the game DLL's hostage manager still points at it, and the next think then reads
freed memory (that was the crash), and this engine interface exposes no damage or
kill entry point.  So it does what is safe: the hostage is made invisible,
non-solid, targetable-by-nothing and moved far below the map, out of the count,
and the saved point it stood on is deleted from <map>.cfg so it does not come
back.  The edict itself returns to the engine at the next map load.

<player> is "#<userid>" or a piece of the name, ignoring case (for example
"hostage_move 3 skuny").  What "current place" means is the player's own origin
and facing at the moment the command runs — the console has no position of its
own.

A bare "hostage_add" is "add one at my place": a server command carries no caller
(this engine table has no client index for commands), so the single human player
in the server is used and the bots are skipped.  With no human, or with more than
one, the command says so instead of guessing: name the player
("hostage_add #12") or give coordinates.

Saved set format, one point per line ('//' or ';' starts a comment):

  x y z yaw

Typical session:

  hostage_cap 3
  hostage_add                        (a hostage now, at your own place)
  hostage_move 3 skuny               (or place it where somebody stands)
  hostage_save                       (that point is now in <map>.cfg)
  changelevel <map>                  (the map loads with 3 hostages, all walking)
  hostage_del 3                      (out of play now, point deleted)

hostage_save and hostage_reset change only the file; the world keeps its
hostages until hostage_del, or until the map is loaded again.

Console output, one block per map load:

  hostage_cap: map load, cap=2
  hostage_cap: hostage_entity 1 spawned
  hostage_cap: hostage_entity 2 spawned
  hostage_cap: hostage_entity 3 skipped (cap 2)
  hostage_cap: map ready, 2 hostage(s) in the world, 1 skipped (cap 2)

Install
-------
From this folder:

  ./install.sh /path/to/cstrike              # picks by this machine
  ./install.sh /path/to/cstrike linux32
  ./install.sh /path/to/cstrike linux64
  ./install.sh /path/to/cstrike windows

It forwards to the install.sh inside the chosen folder, so you can run that one
directly instead.  The Linux installers copy the plugin, the suite, the configs
and the models, and write the metamod line for you; they print the two AMXX lines
(reapi in modules.ini, cs16_hostage_suite.amxx in plugins.ini) instead of editing
those files, and they never overwrite a hostage .cfg that is already on the
server.  Stop the server first - overwriting a loaded .amxx corrupts it.

By hand, per server, copy that folder's addons (and models/) into cstrike/ and
add one line to cstrike/addons/metamod/plugins.ini:

  windows:  win32 addons/hostagecap/dlls/hostage_cap_mm.dll
  linux32:  linux addons/hostagecap/dlls/hostage_cap_mm_i386.so
  linux64:  linux addons/hostagecap/dlls/hostage_cap_mm_amd64.so

Then restart and check:

  meta list          (Buxna Taoci Metamod should be RUN)
  hostage_status     (map, cap, world count, saved points)
  amx_plugins        (Hostage Suite 1.0, on the Linux packages)

ReAPI
-----
Both Linux folders ship the module and its headers:
  addons/amxmodx/modules/reapi_amxx_i386.so     ReAPI 5.29 (ELF32 i386, 569620 B)
  addons/amxmodx/scripting/include/reapi*.inc   the matching script headers
so the suite's round flow works and its sources can be recompiled on the server.

What the cap plugin does with ReAPI: nothing.  ReAPI is an AMXX module running
above the game DLL; the cap sits below it in metamod and only hooks
pfnSpawn/pfnServerActivate, so both load at the same time - the live test server
here runs ReAPI alongside it with the cap active.

Enabling it: modules.ini gets "reapi" uncommented.  The installers copy the
module but do not edit modules.ini; they print a warning if the line is still
commented out.

32 vs 64 bit: reapi_amxx_i386.so is the only Linux ReAPI build that exists -
upstream publishes no amd64 Linux module and this project has none.  A 64-bit
AMXX asks the loader for reapi_amxx_amd64.so, so in linux64/ the shipped file is
inert until such a build exists.

Uninstall
---------
Remove the plugins.ini line(s) and restart.  This plugin writes no .bsp and no
AMXX file; the only files it creates are its own <map>.cfg sets under
addons/amxmodx/configs/hostages/, which you can delete.

Requirements / notes
--------------------
- Metamod interface 5:13 or newer (Metamod 1.19+, Metamod-P, Metamod-R).  Engine
  functions arrive through GiveFnptrsToDll, which every metamod build calls
  before Meta_Query, so it is not tied to mm-p.  Server commands are registered
  on the first hook call for the same reason: at Meta_Attach the engine table is
  not there yet.
- Linux packages expect an existing addons/amxmodx (the suite goes there).
- The Windows DLL imports the Universal CRT (api-ms-win-crt-*), present on
  Windows 10+; KB2999226 on older Windows.

Known limits
------------
- The count comes from the world's edict list (the array pfnServerActivate
  hands over), not from pfnFindEntityByString: on ReGameDLL that search returns
  edicts that do not match the class asked for and never reaches an end.
- A hostage created at runtime is spawned through the game DLL's pfnSpawn, so it
  is a real CHostage with its models precached at map load.  Walking and rescue
  of a created hostage have not been verified in-game from the console side.
- A map that has more hostages in its .bsp still has them in the file; they are
  just not spawned.
- The Linux builds were verified statically only (ELF class, machine, imported
  symbols).  No Linux host was available here, so they have not been loaded by
  metamod on a real Linux server yet.
