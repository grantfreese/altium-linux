#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Builds the Windows helpers Altium Designer 26 needs under Wine, with clang + lld-link (no MinGW, no
# Windows SDK, no C runtime). Adapted from scripts/build.sh of altium-on-linux (see LICENSE-MIT).
#
#   build.sh <output dir>   -> cmd.exe, start.exe, SHFolder.dll
set -euo pipefail

SRC=$(cd "$(dirname "$0")" && pwd)
OUT=$(realpath -m "${1:?usage: build.sh <output dir>}")
OBJ=$OUT/obj

for tool in clang lld-link llvm-dlltool; do
    command -v "$tool" >/dev/null || { echo "missing $tool (package clang, lld, llvm)" >&2; exit 1; }
done
mkdir -p "$OBJ"

# -fasynchronous-unwind-tables: -ffreestanding drops the .pdata that lets an exception unwind through
# the proxy's hooks.
CFLAGS=(--target=x86_64-pc-windows-msvc -O2 -ffreestanding -fno-builtin -fasynchronous-unwind-tables
        -mno-stack-arg-probe -fno-stack-protector -Wall -Wextra)

importlib() {   # <def file>: an x64 import library
    local lib
    lib=$OBJ/$(basename "${1%.def}").$(basename "$(dirname "$1")").lib
    llvm-dlltool -m i386:x86-64 -d "$1" -l "$lib"
    echo "$lib"
}

link_exe() {   # <name> <source> <def files...>
    local name=$1 src=$2; shift 2
    local libs=() def
    for def in "$@"; do libs+=("$(importlib "$def")"); done
    clang "${CFLAGS[@]}" -c "$src" -o "$OBJ/$name.obj"
    lld-link /nologo /Brepro /entry:start_entry /subsystem:console /nodefaultlib /machine:x64 \
        /out:"$OUT/$name.exe" "$OBJ/$name.obj" "${libs[@]}"
}

link_exe cmd "$SRC/cmdshim/cmdshim.c" "$SRC/cmdshim/kernel32.def" "$SRC/cmdshim/shell32.def"
link_exe start "$SRC/startshim/startshim.c" "$SRC/startshim/kernel32.def" "$SRC/startshim/shell32.def"

clang "${CFLAGS[@]}" -c "$SRC/shfolderproxy/shfolderproxy.c" -o "$OBJ/shfolderproxy.obj"
lld-link /nologo /Brepro /dll /entry:DllMain /nodefaultlib /machine:x64 \
    /def:"$SRC/shfolderproxy/shfolder.def" /out:"$OUT/SHFolder.dll" "$OBJ/shfolderproxy.obj" \
    "$(importlib "$SRC/shfolderproxy/kernel32.def")" "$(importlib "$SRC/shfolderproxy/ntdll.def")" \
    "$(importlib "$SRC/shfolderproxy/gdi32.def")"
rm -f "$OUT/SHFolder.lib" "$OUT/SHFolder.exp"
