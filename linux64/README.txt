Buxna Taoci Metamod + Hostage Suite - Linux 64-bit
==================================================
ONLY for a 64-bit engine binary.  A normal hlds_linux or ReHLDS is 32-bit: use
../linux32/ there.  Loaded into a 32-bit server the plugin shows "badf load" in
meta list and the cap does not apply (everything else still installs fine).

  addons/hostagecap/dlls/hostage_cap_mm_amd64.so  metamod cap plugin (64-bit)
  addons/amxmodx/plugins/cs16_hostage_suite.amxx  AMXX hostage suite
  addons/amxmodx/modules/reapi_amxx_i386.so       ReAPI 5.29 - 32-bit only, see below
  addons/amxmodx/configs/hostages/*.cfg           per-map hostage sets
  addons/amxmodx/scripting/                       .sma + .inc incl. reapi headers (rebuild only)
  models/3dm_hossie01..04.mdl                     hostage models
  tools/*.mjs                                     for the machine that owns maps

Everything except the cap plugin is architecture independent (.amxx is bytecode,
.mdl is data), so the suite is identical to ../linux32/.

Install, server stopped:
  ./install.sh /path/to/hlds/cstrike

Then set by hand:
  addons/amxmodx/configs/modules.ini   ->  reapi   (the module is installed, but see below)
  addons/amxmodx/configs/plugins.ini   ->  cs16_hostage_suite.amxx
  addons/metamod/plugins.ini           ->  linux addons/hostagecap/dlls/hostage_cap_mm_amd64.so
                                           (the installer writes this one)

Check after restart:
  meta list     -> Buxna Taoci Metamod  v1.5  RUN
  hostage_cap   -> 2
  hostage_status -> map, cap, hostages in the world, saved points

Live commands (running server, no restart, no node - full list in ../README.txt):
  hostage_cap [n]                       cap; applied at the next map load
  hostage_add                           create one where you stand, now
  hostage_add <x> <y> <z> [yaw]         create one at a point
  hostage_add <player>                  create one where a player stands
  hostage_move <n> <player>|<x> <y> <z> move hostage n
  hostage_del <n> | <player>            take a hostage out of play for good
  hostage_save / hostage_load / hostage_reset

A bare "hostage_add" uses the single human player in the server (bots are
skipped); with no human, or more than one, name the player ("hostage_add #12")
or give coordinates.

Per-map sets ship for cs_assault, cs_assault_upc, cs_bikini, cs_cock, cs_havana,
cs_italy, cs_office, cs_rio; add more with hostage_save.  install.sh copies
models/3dm_hossie01..04.mdl over any file of that name in cstrike/models, so
back yours up first if you customised them.

ReAPI note: the module shipped here is reapi_amxx_i386.so because no 64-bit
Linux build of ReAPI exists anywhere - not upstream, not in this project.  A
64-bit AMXX looks for reapi_amxx_amd64.so, so the file sits there unused and
harmless.  On a 64-bit stack the suite's round flow needs a 64-bit ReAPI build
that you would have to compile or obtain yourself.

Requirement: a 64-bit metamod build for your engine.  There is no 64-bit Metamod
release for HLDS/ReHLDS today, so this build only becomes loadable if you run a
64-bit engine fork together with its 64-bit metamod.

libc: libc.so.6 is the only needed library, highest tag GLIBC_2.7, so any glibc
from 2.7 up works.
Verified statically only (no Linux host here to load it).
