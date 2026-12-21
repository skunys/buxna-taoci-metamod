# Build hostage_cap for Linux with Zig (clang + lld, no multilib needed).
#
  make            # both: hostage_cap_mm_i386.so and hostage_cap_mm_amd64.so
  make linux32    # 32-bit only (normal hlds_linux / ReHLDS)
  make linux64    # 64-bit only (needs a 64-bit engine)
  make ZIG=zig    # use a zig from PATH instead of the one in .toolchain

ZIG ?= $(if $(wildcard .toolchain/ziglang/zig.exe),.toolchain/ziglang/zig.exe,zig)

FLAGS  = -shared -fPIC -O2 -fno-exceptions -fno-rtti -Wno-writable-strings \
         -Wno-unknown-attributes \
         -Iinclude/metamod -Iinclude/hlsdk/common -Iinclude/hlsdk/dlls \
         -Iinclude/hlsdk/engine -Iinclude/hlsdk/pm_shared

TARGET32 = hostage_cap_mm_i386.so
TARGET64 = hostage_cap_mm_amd64.so

all: linux32 linux64
linux32: $(TARGET32)
linux64: $(TARGET64)

$(TARGET32): hostage_cap.cpp
	$(ZIG) c++ -target x86-linux-gnu.2.17 $(FLAGS) hostage_cap.cpp -o $(TARGET32)

$(TARGET64): hostage_cap.cpp
	$(ZIG) c++ -target x86_64-linux-gnu.2.17 $(FLAGS) hostage_cap.cpp -o $(TARGET64)

clean:
	rm -f $(TARGET32) $(TARGET64)

.PHONY: all linux32 linux64 clean
