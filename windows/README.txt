Buxna Taoci Metamod - Windows build
===================================
Contents:
  addons/hostagecap/dlls/hostage_cap_mm.dll

Install (cstrike/addons/metamod/plugins.ini must already exist):
  1. copy this folder's "addons" into your cstrike folder
  2. add to cstrike/addons/metamod/plugins.ini:
       win32 addons/hostagecap/dlls/hostage_cap_mm.dll
  3. restart, then:  meta list   ->  Buxna Taoci Metamod  RUN

Or from the package root:  ./install.sh /path/to/cstrike windows

Needs: metamod (any 1.19+ / mm-p / Metamod-R, interface 5:13).
Needs: Universal CRT (built into Windows 10+; KB2999226 on older Windows).
ReAPI: not a dependency. Runs next to ReAPI and other metamod plugins.
