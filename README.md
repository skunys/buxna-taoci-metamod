# Buxna Taoci — Metamod hostage cap + AMXX Hostage Suite

A Counter-Strike 1.6 server package for hostage maps. It controls how many hostages a map has, and it adds hostage behaviour in AMXX.

- **Metamod plugin `hostage_cap`** (v1.5, "Buxna Taoci Metamod"): sets a maximum hostage count, fills a map up to that count from a saved set of points, and lets admins add, move, delete, save and load hostages on a running server. It does not change the `.bsp` file.
- **AMXX plugin `cs16_hostage_suite.amxx`** (Hostage Suite 1.0): one plugin that joins five old plugins — hostage AI (ladders, ducking, doors, jump, fall), hostage protection, hostage models, hostage placement editor, and round time bonus when a CT takes a hostage.
- **AMXX module `reapi`** (ReAPI 5.29, Linux 32-bit): needed by the round time part.

Map file names stay stock. Clients do not download maps again. Two servers with different caps can share the same map files.

## Links

- Project page: https://skunys.github.io/buxna-taoci-metamod/
- GitHub repository: https://github.com/skunys/buxna-taoci-metamod
- GitHub Issues (bugs, Linux test reports, questions): https://github.com/skunys/buxna-taoci-metamod/issues
- GitHub Discussions: https://github.com/skunys/buxna-taoci-metamod/discussions
- AlliedModders — AMXX - Hostage Limit (`hostage_cap_mm`): https://forums.alliedmods.net/showthread.php?t=353522
- AlliedModders — Buxna Hostage Suit 1.5 (New Plugin Submissions): https://forums.alliedmods.net/showthread.php?t=353448
- AlliedModders — Buxna Hostage Suit 1.5 (Suggestions / Requests): https://forums.alliedmods.net/showthread.php?t=353447

## Download

Ready-made archives are in [`dist/`](dist/):

| Archive | For | Notes |
|---|---|---|
| `buxna-taoci-metamod-v1.5-linux32.tar.gz` | Normal `hlds_linux` and ReHLDS (32-bit) | Full package: cap plugin + AMXX suite + ReAPI + configs + models |
| `buxna-taoci-metamod-v1.5-linux64.tar.gz` | 64-bit engine only | Same as linux32, with the 64-bit cap plugin |
| `buxna-taoci-metamod-v1.5-windows.tar.gz` | Windows server | Cap plugin only |

Check the files before unpacking:

```sh
cd dist
sha256sum -c SHA256SUMS
```

Then:

```sh
tar -xzf buxna-taoci-metamod-v1.5-linux32.tar.gz
cd buxna-taoci-metamod-v1.5-linux32
./install.sh /path/to/hlds/cstrike
```

Stop the server first. Overwriting a loaded `.amxx` corrupts it.

Pick by the engine binary, not by the OS. A normal `hlds_linux` and ReHLDS are 32-bit, so `linux32` is the normal choice. The Linux package needs only `libc.so.6` (highest tag GLIBC_2.7), so it runs on glibc 2.7 and newer. The Windows DLL needs the Universal CRT (Windows 10+, or KB2999226 on older Windows).

## What must be set by hand

The installer copies the files and writes the metamod line. It prints the AMXX lines but does not edit those files.

1. `cstrike/addons/metamod/plugins.ini` (written by the installer for you):

   ```
   linux addons/hostagecap/dlls/hostage_cap_mm_i386.so
   ```

   Use `hostage_cap_mm_amd64.so` for a 64-bit engine, or `win32 addons/hostagecap/dlls/hostage_cap_mm.dll` on Windows.

2. `cstrike/addons/amxmodx/configs/modules.ini` — uncomment:

   ```
   reapi
   ```

3. `cstrike/addons/amxmodx/configs/plugins.ini` — turn off the old separate plugins and add the suite:

   ```
   ;prometheus.amxx
   ;hp.amxx
   ;cs16_hostage_models.amxx
   ;cs16_hostage_editor.amxx
   ;cs16_round_flow.amxx
   cs16_hostage_suite.amxx
   ```

4. Restart the server, then check:

   ```
   meta list          -> Buxna Taoci Metamod  v1.5  RUN
   hostage_status     -> map, cap, hostages in the world, saved points
   amx_plugins        -> Hostage Suite 1.0  running
   ```

## Quick use

```
hostage_cap 3            set the cap (applies at the next map load)
hostage_add              create a hostage where you stand, now
hostage_move 3 <player>  move hostage 3 to a player's place
hostage_save             write addons/amxmodx/configs/hostages/<map>.cfg
changelevel <map>        the map loads with the hostages walking
```

A hostage created in the middle of a round stands still and cannot be rescued. The full effect comes after the next map load. The full command list is in [`UPUTSTVO-SR.md`](UPUTSTVO-SR.md) and [`README.txt`](README.txt).

## Folder layout

```
linux32/    full package for 32-bit Linux (HLDS / ReHLDS)
linux64/    full package for a 64-bit engine
windows/    cap plugin only (Windows)
src/        hostage_cap.cpp, hostage_cap.def, Makefile, build headers, BUILD.txt
dist/       the three .tar.gz archives and SHA256SUMS
docs/       buxna-plugins-explained.md — what each plugin does and how
AMXX druge verzije/  older compiled builds of the suite (AMXX 1.8, 1.9, 1.10)
UPUTSTVO-SR.md  full guide in Serbian (install + every command)
README.txt      full guide in English
install.sh      picks the right build and runs its installer
index.html      project page for GitHub Pages
```

Each Linux folder is an `addons/` overlay for `cstrike/`. Apart from the cap plugin, the suite files are architecture independent (`.amxx` is bytecode, `.mdl` is data), so both Linux folders carry the same suite.

`hostage_cap_mm/` and `hostage_cap_mm.zip` are older copies of the same folders. They are listed in `.gitignore`, so they stay on your disk but are not in the git repository.

## Help wanted: test on Linux

The Linux builds are checked statically only (ELF class, machine, imported symbols). The README notes that no Linux host was available to load them in metamod yet. The first real test is `meta list` on a Linux server.

What is known about the Linux binaries (checked in the `.so` files):

- The cap plugin is built as 32-bit ELF (`i386`) and installs under `linux32/`.
- It needs only `libc.so.6`. The highest glibc tag it asks for is `GLIBC_2.7`. It has no `libstdc++` dependency.
- It uses the game library functions `pfnSpawn` and `pfnServerActivate`.

How the cap answers a round restart (from `README.txt`): the cap runs on every `pfnSpawn` call, not only once at map load. When the game tries to spawn a hostage above the cap, that spawn is stopped and the entity is removed. So a round restart, or a `sv_restart` that respawns hostages, passes the same check again.

If you test the Linux builds, please report what you see in a GitHub issue: https://github.com/skunys/buxna-taoci-metamod/issues/new — or start a thread in GitHub Discussions: https://github.com/skunys/buxna-taoci-metamod/discussions. A log block from the console after map load helps most:

```
hostage_cap: map load, cap=2
hostage_cap: hostage_entity 1 spawned
hostage_cap: hostage_entity 2 spawned
hostage_cap: hostage_entity 3 skipped (cap 2)
hostage_cap: map ready, 2 hostage(s) in the world, 1 skipped (cap 2)
```

Tell us the engine you used (stock `hlds_linux` or ReHLDS with ReGameDLL), the `meta list` output, and any error message. Pull requests for Linux fixes are welcome. The cap plugin source is in [`src/`](src/) with its headers and build notes.

## Known limits

- The Linux builds were checked statically only (ELF class, machine, imported symbols). The README notes that no Linux host was available to load them in metamod yet.
- The 64-bit Linux package needs a 64-bit metamod build for your engine. There is no 64-bit Metamod release for HLDS/ReHLDS today. The shipped `reapi_amxx_i386.so` is 32-bit only, so the suite's round flow needs a 64-bit ReAPI build on a 64-bit stack.
- The Windows package holds only the cap plugin. The README says the AMXX suite has its own Windows package, which is not in this folder.

## GitHub Pages

`index.html` in the repo root is a one-page site with the summary and download links. To publish it: open the repository on GitHub, go to **Settings → Pages**, set **Source** to **Deploy from a branch**, choose branch `main` and folder `/ (root)`, then save.

## More detail

- [`docs/buxna-plugins-explained.md`](docs/buxna-plugins-explained.md) — every plugin and module: what it does, how it hooks into the game, what the player sees, commands and cvars.
- [`UPUTSTVO-SR.md`](UPUTSTVO-SR.md) — full guide in Serbian.
