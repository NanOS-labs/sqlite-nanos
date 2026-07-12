#!/bin/sh
# build.sh — cross-build SQLite into libsqlite.ndl for NanOS, inside the nanos-build container.
#
# Lives in the SQLite fork (the fork owns its port build); NanOS only copies the produced
# libsqlite.ndl into its image. Mounts: /sqlite = this fork, /src = the NanOS repo (for the
# cross-toolchain artifacts: nxhdr.o + libc.ndl.a + dll.ld + mknx, and the libc-glue headers).
#
# Built from a COPY on the container's case-sensitive fs (the macOS bind mount is
# case-insensitive: our -Ikernel pulls <string.h> -> String.h otherwise). SQLite ships as a
# single amalgamation, so there is no configure step — we just compile sqlite3.c with the
# right freestanding/port flags, link it as a NanOS shared library (dll.ld + nxhdr + the libc
# import library), and let mknx emit the .ndl export/relocation tables.
set -e
HERE=/sqlite/nanos
NANOS=/src
PICO=/opt/picolibc/i686-elf
GCC=i686-elf-gcc
STAGE=/tmp/sqlite-build

echo "== staging to $STAGE (case-sensitive fs) =="
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp /sqlite/sqlite3.c /sqlite/sqlite3.h "$HERE/compat.c" "$STAGE/"
cd "$STAGE"

# Freestanding compile against picolibc + the NanOS libc-glue headers (same recipe nx-gcc
# uses for bash). -iquote kernel lets sqlite see kernel headers if ever needed; harmless here.
CFLAGS="-ffreestanding -isystem $PICO/include -D_DEFAULT_SOURCE -D_GNU_SOURCE \
  -fno-pic -fno-stack-protector -fcommon -Os -w \
  -I$NANOS/user/libc-glue/include -iquote $NANOS/kernel \
  -include $NANOS/user/libc-glue/compat-decls.h \
  -include $NANOS/user/libc-glue/nx-dllimport.h"   # errno/stdin/stdout/stderr -> libc.ndl IAT slots

# Port config: the unix VFS, but single-threaded, no extension loading, no WAL, no real mmap
# or dir-sync (databases live on the in-memory tmpfs). seekAndRead/Write (no pread/pwrite,
# which NanOS libc lacks); TEMP_STORE=3 keeps temp tables in memory (no scratch files).
SQLITE_FLAGS="-DSQLITE_OS_UNIX=1 -DSQLITE_THREADSAFE=0 -DSQLITE_OMIT_LOAD_EXTENSION \
  -DSQLITE_MAX_MMAP_SIZE=0 -DSQLITE_DEFAULT_MMAP_SIZE=0 -DSQLITE_OMIT_WAL \
  -DSQLITE_DISABLE_DIRSYNC=1 -DSQLITE_TEMP_STORE=3 -DSQLITE_OMIT_POPEN \
  -DHAVE_FDATASYNC=0 -DHAVE_USLEEP=1 -DHAVE_READLINK=0 -DHAVE_LSTAT=1 \
  -DSQLITE_DEFAULT_MEMSTATUS=0 -DSQLITE_ENABLE_LOCKING_STYLE=0"

echo "== compile sqlite3.c (amalgamation) =="
$GCC $CFLAGS $SQLITE_FLAGS -c sqlite3.c -o sqlite3.o
echo "== compile compat shims =="
$GCC $CFLAGS -c compat.c -o compat.o

echo "== link as a NanOS shared library (dll.ld + nxhdr + libc import lib) =="
$GCC -nostdlib -Wl,--emit-relocs -T "$NANOS/user/dll.ld" -o libsqlite.elf \
  "$NANOS/bin/nxhdr.o" sqlite3.o compat.o "$NANOS/bin/libc.ndl.a" -lgcc

echo "== mknx -> libsqlite.ndl (export the public C API, needs libc.ndl) =="
"$NANOS/bin/mknx" libsqlite.elf "$HERE/libsqlite.ndl" --dll --export-all --need libc.ndl
ls -l "$HERE/libsqlite.ndl"

echo "== import library libsqlite.ndl.a (programs link this to call sqlite3_*) =="
rm -rf imp && mkdir -p imp
"$NANOS/bin/mknx" libsqlite.elf imp --implib --export-all --soname libsqlite.ndl
for f in imp/*.s; do nasm -f elf "$f" -o "${f%.s}.o"; done
rm -f libsqlite.ndl.a && ar rcs libsqlite.ndl.a imp/*.o

echo "== sqltest.nxe (demo client: links libsqlite.ndl + libc.ndl) =="
cp "$HERE/sqltest.c" .
$GCC $CFLAGS -I/sqlite -c sqltest.c -o sqltest.o
i686-elf-gcc -nostdlib -Wl,--emit-relocs -T "$NANOS/user/nx.ld" -o sqltest.elf \
  "$NANOS/bin/crt0.o" "$NANOS/bin/nxhdr.o" sqltest.o libsqlite.ndl.a "$NANOS/bin/libc.ndl.a" -lgcc
"$NANOS/bin/mknx" sqltest.elf "$HERE/sqltest.nxe" --need libsqlite.ndl --need libc.ndl
ls -l "$HERE/sqltest.nxe"
