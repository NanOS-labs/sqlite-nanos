#!/bin/sh
# build.sh — RETIRED with the i686 flow (2026-07-13).
#
# This was the original standalone 32-bit build (i686-elf-gcc + /opt/picolibc/i686-elf +
# NanOS user/nx.ld + 32-bit mknx — none of which exist anymore). The x86_64 build is driven
# from the NanOS repo instead:
#
#   cd ~/Projects/NanOS && make sqlite
#
# which runs scripts/nx-port-build.sh sqlite3 in the nanos-build container against this fork
# (sqlite3.c + nanos/compat.c), producing sqlite3.nxe + libsqlite.ndl{,.a}. The port flags
# (unix VFS single-threaded, no WAL/mmap/dirsync, TEMP_STORE=3, seekAndRead/Write) live there.
# History: `git log -- nanos/build.sh` has the full original script.
echo "RETIRED: build via the NanOS repo — cd ~/Projects/NanOS && make sqlite (see comments)" >&2
exit 1
