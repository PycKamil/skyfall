#!/bin/bash
set -e
mkdir -p build
for source in src/*.c vendor/cJSON.c; do
  echo "Compiling $source"
  python -m ziglang cc -target x86_64-windows-gnu -U_WIN32_WINNT -D_WIN32_WINNT=0x0A00 -O2 -std=c17 -Wall -Werror -Ivendor -c "$source" -o "build/$(basename "$source" .c).o"
done
python -m ziglang rc /fo build/skyfall.res skyfall.rc
python -m ziglang cc -target x86_64-windows-gnu -O2 -s -municode -Wl,--subsystem,windows build/*.o build/skyfall.res -o build/Skyfall.exe -luser32 -lgdi32 -lshell32 -lole32 -loleaut32 -ladvapi32 -lcrypt32 -lwinhttp -ld3d11 -ld2d1 -ldwrite -luuid
