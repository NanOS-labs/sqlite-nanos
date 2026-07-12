/*
 * sqltest — a tiny NanOS client that links libsqlite.ndl and exercises the SQL engine on an
 * in-memory database (no file VFS needed): version, CREATE/INSERT, then a SELECT printed via
 * a callback. Proves the .ndl loads, the import-by-name binding works, and SQLite runs.
 */
#include <stdio.h>
#include "sqlite3.h"

static int row(void *u, int n, char **vals, char **cols) {
	(void) u;
	for (int i = 0; i < n; i++)
		printf("  %s=%s", cols[i], vals[i] ? vals[i] : "NULL");
	printf("\n");
	return 0;
}

int main(void) {
	printf("sqltest: sqlite %s\n", sqlite3_libversion());

	sqlite3 *db = 0;
	if (sqlite3_open(":memory:", &db) != SQLITE_OK) {
		printf("sqltest: open failed: %s\n", sqlite3_errmsg(db));
		return 1;
	}
	char *err = 0;
	sqlite3_exec(db, "CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT);", 0, 0, &err);
	sqlite3_exec(db, "INSERT INTO t(name) VALUES('nanos'),('sqlite'),('ndl');", 0, 0, &err);
	if (err) { printf("sqltest: exec error: %s\n", err); sqlite3_free(err); }

	printf("sqltest: rows ->\n");
	if (sqlite3_exec(db, "SELECT id, name FROM t ORDER BY id;", row, 0, &err) != SQLITE_OK) {
		printf("sqltest: select error: %s\n", err ? err : "?");
		sqlite3_free(err);
	}
	sqlite3_close(db);

	/* File VFS: a persistent DB on the writable tmpfs. Create + insert, close, reopen, count —
	 * proving the unix VFS (open/read/write/lseek/fstat on /tmp) and durability across opens. */
	const char *path = "/tmp/sqltest.db";
	sqlite3 *fdb = 0;
	if (sqlite3_open(path, &fdb) != SQLITE_OK) {
		printf("sqltest: file open failed: %s\n", sqlite3_errmsg(fdb));
		return 1;
	}
	sqlite3_exec(fdb, "PRAGMA journal_mode=MEMORY;", 0, 0, &err);   /* no -journal file on tmpfs */
	sqlite3_exec(fdb, "CREATE TABLE IF NOT EXISTS log(msg TEXT);", 0, 0, &err);
	sqlite3_exec(fdb, "INSERT INTO log VALUES('boot'),('hello');", 0, 0, &err);
	if (err) { printf("sqltest: file exec error: %s\n", err); sqlite3_free(err); }
	sqlite3_close(fdb);

	sqlite3_open(path, &fdb);             /* reopen: data must still be there */
	printf("sqltest: file db rows ->\n");
	sqlite3_exec(fdb, "SELECT rowid, msg FROM log;", row, 0, &err);
	if (err) { printf("sqltest: reopen error: %s\n", err); sqlite3_free(err); }
	sqlite3_close(fdb);

	printf("sqltest: done\n");
	return 0;
}
