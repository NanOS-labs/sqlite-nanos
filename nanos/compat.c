/*
 * compat.c — the one POSIX gap SQLite's unix VFS hits on NanOS: advisory file locking.
 *
 * Everything else SQLite's VFS needs (open/read/write/lseek/fstat/fsync/fdatasync/ftruncate/
 * unlink/access/mkdir/rmdir) is now REAL: NanOS's ext2/ext4 driver is fully read-write with
 * JBD2 journaling, so a database on /disks/main is genuinely durable and crash-consistent.
 * We therefore do NOT stub out fsync/ftruncate (the old in-memory-/tmp port did) — those must
 * reach the disk for SQLite's rollback-journal recovery to be sound.
 *
 * The remaining mismatch is POSIX advisory locks: NanOS's fcntl forwards (fd, cmd, int arg) to
 * the kernel, which implements no F_SETLK/F_GETLK byte-range locking — and the int-typed arg
 * would truncate the `struct flock *` pointer anyway. SQLite would then see a "disk I/O error"
 * on the first write transaction. NanOS runs effectively one writer per database file, so
 * locking is a safe no-op: report every region as unlocked (F_GETLK) and let every lock
 * acquire/release succeed (F_SETLK/F_SETLKW). This strong definition overrides the libc.ndl
 * import (linked ahead of the archive), so SQLite calls THIS fcntl, not the kernel's.
 *
 * Lives in the SQLite fork, not in NanOS — the NanOS `make sqlite` target only compiles it in.
 */
#include <fcntl.h>      /* F_GETLK / F_SETLK / F_SETLKW, struct flock */
#include <stdarg.h>
#include <syscall.h>    /* syscall(), for delegating non-lock commands to the kernel */

#ifndef SYS_fcntl
#define SYS_fcntl 55    /* x86_64-nanos fcntl (kernel/SyscallNr.h) */
#endif

int fcntl(int fd, int cmd, ...) {
	va_list ap;
	va_start(ap, cmd);

	switch (cmd) {
	case F_GETLK: {
		struct flock *fl = va_arg(ap, struct flock *);
		va_end(ap);
		if (fl) fl->l_type = F_UNLCK;   /* no conflicting lock — region is free */
		return 0;
	}
	case F_SETLK:
	case F_SETLKW:
		va_end(ap);
		return 0;                       /* acquire/release always "succeeds" */
	default: {
		/* F_GETFD/F_SETFD (FD_CLOEXEC), F_GETFL/F_SETFL (O_NONBLOCK), ... — real kernel fcntl. */
		long arg = va_arg(ap, long);
		va_end(ap);
		return (int) syscall(SYS_fcntl, (long) fd, (long) cmd, arg);
	}
	}
}
