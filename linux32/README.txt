Buxna Taoci Metamod + Hostage Suite - Linux 32-bit
==================================================
Complete package for hlds_linux / ReHLDS (both 32-bit).

  addons/hostagecap/dlls/hostage_cap_mm_i386.so   metamod cap plugin
  addons/amxmodx/plugins/cs16_hostage_suite.amxx  AMXX hostage suite
  addons/amxmodx/modules/reapi_amxx_i386.so       ReAPI 5.29 module (needed by the suite)
  addons/amxmodx/configs/hostages/*.cfg           per-map hostage sets
  addons/amxmodx/scripting/                       .sma + .inc incl. reapi headers (rebuild only)
  models/3dm_hossie01..04.mdl                     hostage models
  tools/*.mjs                                     for the machine that owns maps

Install, server stopped:
  ./install.sh /path/to/hlds/cstrike

The installer puts the ReAPI module in addons/amxmodx/modules/. Then set by hand:
  addons/amxmodx/configs/modules.ini   ->  reapi   (uncomment; it is installed already)
  addons/amxmodx/configs/plugins.ini   ->  cs16_hostage_suite.amxx
                                           (comment out the old separate ones)
  addons/metamod/plugins.ini           ->  linux addons/hostagecap/dlls/hostage_cap_mm_i386.so
                                           (the installer writes this one)

Check after restart:
  meta list     -> Buxna Taoci Metamod  v1.5  RUN
  hostage_cap   -> 2
  hostage_status -> map, cap, hostages in the world, saved points
  amx_plugins   -> Hostage Suite 1.0  running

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

Notes
  - The .amxx is architecture independent; the suite is identical in ../linux64/.
  - Per-map sets ship for cs_assault, cs_assault_upc, cs_bikini, cs_cock,
    cs_havana, cs_italy, cs_office, cs_rio; add more with hostage_save.
  - Hostage models: install.sh copies models/3dm_hossie01..04.mdl over any file
    of that name in cstrike/models.  Back yours up first if you customised them.
  - ReAPI 5.29 i386 is shipped (module + the .inc headers for rebuilds); only the
    suite's round flow needs it, never the cap plugin.
  - libc: libc.so.6 is the only needed library, highest tag GLIBC_2.7, so any
    glibc from 2.7 up works.
  - Verified statically only (no Linux host here to load it).
