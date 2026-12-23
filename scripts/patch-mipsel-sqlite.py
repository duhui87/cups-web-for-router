#!/usr/bin/env python3
"""Switch a throwaway cups-web source copy to a CGO SQLite driver.

cups-web stores data with modernc.org/sqlite, a pure-Go port that has no
32-bit MIPS support. MT7620 routers are mipsel_24kc, so the only way to run
cups-web there is to link the real SQLite C library through cgo
(github.com/mattn/go-sqlite3).

This script is applied to $BUILD_DIR/src-mipsel only. The original checkout is
never modified. It fails loudly if an expected upstream line is missing, so a
future cups-web upgrade cannot silently produce a broken binary.
"""

import pathlib
import sys

if len(sys.argv) != 2:
    sys.exit("usage: patch-mipsel-sqlite.py <source-dir>")

root = pathlib.Path(sys.argv[1])


def sub(path: str, old: str, new: str) -> None:
    p = root / path
    text = p.read_text(encoding="utf-8")
    if old not in text:
        sys.exit(f"patch target not found in {path}: {old!r}")
    p.write_text(text.replace(old, new, 1), encoding="utf-8")


# 1. Driver registration and DSN name.
sub("internal/store/store.go",
    '_ "modernc.org/sqlite"',
    '_ "github.com/mattn/go-sqlite3"')
sub("internal/store/store.go",
    'sql.Open("sqlite", path)',
    'sql.Open("sqlite3", path)')

# 2. Busy-retry logic uses modernc's error type and SQLITE_BUSY constant.
sub("internal/store/tx_retry.go",
    '\t"modernc.org/sqlite"\n\tsqlite3 "modernc.org/sqlite/lib"\n',
    '\tsqlite3 "github.com/mattn/go-sqlite3"\n')
sub("internal/store/tx_retry.go",
    "\t\tvar sqliteErr *sqlite.Error\n"
    "\t\tif !errors.As(err, &sqliteErr) || sqliteErr.Code()&0xff != sqlite3.SQLITE_BUSY {",
    "\t\tvar sqliteErr sqlite3.Error\n"
    "\t\tif !errors.As(err, &sqliteErr) || sqliteErr.Code != sqlite3.ErrBusy {")

# 3. Swap the module requirement.
sub("go.mod",
    "\tmodernc.org/sqlite v1.50.0",
    "\tgithub.com/mattn/go-sqlite3 v1.14.24")

print("patched mipsel source: modernc.org/sqlite -> mattn/go-sqlite3")
