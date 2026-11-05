// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `db.sqlite` is a SQLite3 C API binding.
//
// ```w
// $import db.sqlite
//
// fn main() {
//   h := sqlite.open(':memory:') or { panic(err.msg()) }
//   sqlite.exec(h, 'CREATE TABLE t (id INTEGER PRIMARY KEY)') or { panic(err.msg()) }
//   sqlite.close(h)
// }
// ```
$import mem

libsqlite3 :: $system_library 'libsqlite3'
$c libsqlite3 {
	#include <sqlite3.h>
	$flag .ld -lsqlite3
}

// SQLite result codes
pub c_ok :: 0
pub c_row :: 100
pub c_done :: 101

// ColumnType is the type of a column value, returned by `column_type`.
pub enum ColumnType {
	integer = 1
	float   = 2
	text    = 3
	blob    = 4
	null    = 5
}

fn sqlite3_open(filename &char, ppdb &&void) int $foreign libsqlite3

fn sqlite3_close(h &void) int $foreign libsqlite3

fn sqlite3_exec(h &void, sql &char, cb &void, arg &void, errmsg &&char) int $foreign libsqlite3

fn sqlite3_prepare_v2(h &void, sql &char, nbyte int, ppstmt &&void, pztail &&char) int $foreign libsqlite3

fn sqlite3_step(stmt &void) int $foreign libsqlite3

fn sqlite3_reset(stmt &void) int $foreign libsqlite3

fn sqlite3_finalize(stmt &void) int $foreign libsqlite3

fn sqlite3_column_count(stmt &void) int $foreign libsqlite3

fn sqlite3_column_type(stmt &void, col int) int $foreign libsqlite3

fn sqlite3_column_int64(stmt &void, col int) i64 $foreign libsqlite3

fn sqlite3_column_double(stmt &void, col int) f64 $foreign libsqlite3

fn sqlite3_column_text(stmt &void, col int) &u8 $foreign libsqlite3

fn sqlite3_column_blob(stmt &void, col int) &void $foreign libsqlite3

fn sqlite3_column_bytes(stmt &void, col int) int $foreign libsqlite3

fn sqlite3_column_name(stmt &void, col int) &u8 $foreign libsqlite3

fn sqlite3_bind_int64(stmt &void, idx int, v i64) int $foreign libsqlite3

fn sqlite3_bind_double(stmt &void, idx int, v f64) int $foreign libsqlite3

fn sqlite3_bind_text(stmt &void, idx int, s &char, n int, destructor &void) int $foreign libsqlite3

fn sqlite3_bind_blob(stmt &void, idx int, p &void, n int, destructor &void) int $foreign libsqlite3

fn sqlite3_bind_null(stmt &void, idx int) int $foreign libsqlite3

fn sqlite3_errmsg(h &void) &u8 $foreign libsqlite3

fn sqlite3_last_insert_rowid(h &void) i64 $foreign libsqlite3

fn sqlite3_changes(h &void) int $foreign libsqlite3

// open opens (or creates) the database file at `path` and returns its handle.
// Pass `':memory:'` as `path` for an in-memory database.
pub fn open(path string, a mem.Allocator) !&void {
	h :&void: nil
	rc :: sqlite3_open(&char(path.str), &h)
	if rc != c_ok {
		msg :: errmsg(h, a)
		if h != nil {
			sqlite3_close(h)
		}
		return error('sqlite: cannot open `${path}`: ${msg}'@error)
	}
	return h
}

// close closes the database `h` and returns `true` on success.
pub fn close(h &void) bool {
	return sqlite3_close(h) == c_ok
}

// exec runs `sql` (one or more `;` separated statements) discarding any result rows.
pub fn exec(h &void, sql string, a mem.Allocator) ! {
	rc :: sqlite3_exec(h, &char(sql.str), nil, nil, nil)
	if rc != c_ok {
		return error('sqlite: exec failed (${rc}): ${errmsg(h, a)}'@error)
	}
}

// prepare compiles the first statement of `sql` and returns the statement handle.
// Release the handle with `finalize`.
pub fn prepare(h &void, sql string, a mem.Allocator) !&void {
	stmt :&void: nil
	rc :: sqlite3_prepare_v2(h, &char(sql.str), int(sql.len), &stmt, nil)
	if rc != c_ok {
		return error('sqlite: prepare failed (${rc}): ${errmsg(h, a)}'@error)
	}
	return stmt
}

// step advances `stmt` and returns the SQLite result code (`c_row`, `c_done`, or an error code).
pub fn step(stmt &void) int {
	return sqlite3_step(stmt)
}

// reset rewinds `stmt` so it can be stepped again, keeping its bindings.
pub fn reset(stmt &void) int {
	return sqlite3_reset(stmt)
}

// finalize releases `stmt`.
pub fn finalize(stmt &void) int {
	return sqlite3_finalize(stmt)
}

// column_count returns the number of result columns of `stmt`.
pub fn column_count(stmt &void) int {
	return sqlite3_column_count(stmt)
}

// column_type returns the type of column `col` for the current row.
pub fn column_type(stmt &void, col int) ColumnType {
	return ColumnType(sqlite3_column_type(stmt, col))
}

// column_int64 returns column `col` of the current row as an `i64`.
pub fn column_int64(stmt &void, col int) i64 {
	return sqlite3_column_int64(stmt, col)
}

// column_double returns column `col` of the current row as an `f64`.
pub fn column_double(stmt &void, col int) f64 {
	return sqlite3_column_double(stmt, col)
}

// column_text returns a copy (via `a` or `context.@allocator`) of column `col` as a string.
pub fn column_text(stmt &void, col int, a mem.Allocator) string {
	p :: sqlite3_column_text(stmt, col)
	if p == nil {
		return ''
	}
	alloc :: __pick_allocator(a, context.@allocator)
	return cstring_to_wstring(p, alloc)
}

// column_blob returns a copy (via `a` or `context.@allocator`) of column `col` as bytes.
pub fn column_blob(stmt &void, col int, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	n :: sqlite3_column_bytes(stmt, col)
	if n <= 0 {
		return []u8{@allocator: alloc}
	}
	p :: sqlite3_column_blob(stmt, col)
	if p == nil {
		return []u8{@allocator: alloc}
	}
	out :: []u8{len: n, @allocator: alloc}
	mem.memcpy(out.data, p, isize(n))
	return out
}

// column_name returns a copy (via `a` or `context.@allocator`) of column `col`'s name.
pub fn column_name(stmt &void, col int, a mem.Allocator) string {
	p :: sqlite3_column_name(stmt, col)
	if p == nil {
		return ''
	}
	alloc :: __pick_allocator(a, context.@allocator)
	return cstring_to_wstring(p, alloc)
}

// bind_int64 binds `v` to placeholder `idx` (1-based) of `stmt`.
pub fn bind_int64(stmt &void, idx int, v i64) int {
	return sqlite3_bind_int64(stmt, idx, v)
}

// bind_double binds `v` to placeholder `idx` (1-based) of `stmt`.
pub fn bind_double(stmt &void, idx int, v f64) int {
	return sqlite3_bind_double(stmt, idx, v)
}

// bind_text binds `s` to placeholder `idx` (1-based) of `stmt`.
// NOTE: `s` is bound without a copy and must outlive the statement.
pub fn bind_text(stmt &void, idx int, s string) int {
	if s.str == nil {
		return sqlite3_bind_text(stmt, idx, c'', 0, nil)
	}
	return sqlite3_bind_text(stmt, idx, &char(s.str), int(s.len), nil)
}

// bind_blob binds `b` to placeholder `idx` (1-based) of `stmt`.
// NOTE: `b` is bound without a copy and must outlive the statement.
pub fn bind_blob(stmt &void, idx int, b []u8) int {
	return sqlite3_bind_blob(stmt, idx, b.data, b.len, nil)
}

// bind_null binds SQL `NULL` to placeholder `idx` (1-based) of `stmt`.
pub fn bind_null(stmt &void, idx int) int {
	return sqlite3_bind_null(stmt, idx)
}

// errmsg returns a copy (via `a` or `context.@allocator`) of the most recent error message of `h`.
pub fn errmsg(h &void, a mem.Allocator) string {
	p :: sqlite3_errmsg(h)
	if p == nil {
		return ''
	}
	alloc :: __pick_allocator(a, context.@allocator)
	return cstring_to_wstring(p, alloc)
}

// last_insert_rowid returns the rowid of the most recent successful `INSERT` on `h`.
pub fn last_insert_rowid(h &void) i64 {
	return sqlite3_last_insert_rowid(h)
}

// changes returns the number of rows changed by the most recent statement on `h`.
pub fn changes(h &void) int {
	return sqlite3_changes(h)
}
