// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import db.sqlite

fn run() ! {
	h :: sqlite.open(':memory:')!
	sqlite.exec(h, 'CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT, score REAL, data BLOB)')!

	ins :: sqlite.prepare(h, 'INSERT INTO t (name, score, data) VALUES (?, ?, ?)')!
	assert sqlite.bind_text(ins, 1, 'Lara') == sqlite.c_ok
	assert sqlite.bind_double(ins, 2, 9.5) == sqlite.c_ok
	assert sqlite.bind_blob(ins, 3, [u8(1), 2, 3]) == sqlite.c_ok
	assert sqlite.step(ins) == sqlite.c_done
	assert sqlite.finalize(ins) == sqlite.c_ok
	assert sqlite.last_insert_rowid(h) == i64(1)
	assert sqlite.changes(h) == 1

	sqlite.exec(h, 'INSERT INTO t (name) VALUES (NULL)')!

	q :: sqlite.prepare(h, 'SELECT id, name, score, data FROM t ORDER BY id')!
	assert sqlite.column_count(q) == 4
	assert sqlite.step(q) == sqlite.c_row
	assert sqlite.column_type(q, 0) == sqlite.c_type_integer
	assert sqlite.column_int64(q, 0) == i64(1)
	assert sqlite.column_name(q, 1) == 'name'
	assert sqlite.column_text(q, 1) == 'Lara'
	assert sqlite.column_double(q, 2) == 9.5
	assert sqlite.column_type(q, 3) == sqlite.c_type_blob
	blob :: sqlite.column_blob(q, 3)
	assert blob.len == 3
	assert blob[2] == u8(3)
	assert sqlite.step(q) == sqlite.c_row
	assert sqlite.column_type(q, 1) == sqlite.c_type_null
	assert sqlite.step(q) == sqlite.c_done
	assert sqlite.reset(q) == sqlite.c_ok
	assert sqlite.step(q) == sqlite.c_row
	assert sqlite.finalize(q) == sqlite.c_ok

	sqlite.exec(h, 'THIS IS NOT SQL') or {
		assert err.msg().contains('sqlite:')
		assert sqlite.close(h)
		println('sqlite_raw OK')
		return
	}
	return error('exec of invalid SQL did not error')
}

// TODO: convert to W `_test.w` once we support it :)
fn main() {
	run() or { panic(err.msg()) }
}
