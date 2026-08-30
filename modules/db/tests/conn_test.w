// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import db

fn values() {
	assert db.val(42).kind == db.ValueKind.integer
	assert db.val(42).i == i64(42)
	assert db.val(u8(7)).i == i64(7)
	assert db.val(i64(-1)).i == i64(-1)
	assert db.val(true).i == i64(1)
	assert db.val(false).i == i64(0)
	assert db.val(2.5).kind == db.ValueKind.real
	assert db.val(2.5).f == 2.5
	assert db.val(f32(1.5)).f == 1.5
	assert db.val('hi').kind == db.ValueKind.text
	assert db.val('hi').s == 'hi'
	assert db.null().kind == db.ValueKind.null
	b :: db.blob([u8(9), 8])
	assert b.kind == db.ValueKind.blob
	assert b.b.len == 2
}

fn run() ! {
	values()

	c := db.open(path: ':memory:')!
	defer {
		c.close()
	}
	c.exec('CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT, score REAL, data BLOB)')!
	n :: c.exec('INSERT INTO t (name, score) VALUES (?, ?)', params: [db.val('Alice'), db.val(9.5)])!
	assert n == 1
	assert c.insert_id() == i64(1)
	c.exec('INSERT INTO t (name, score, data) VALUES (?, ?, ?)',
		params: [db.val('Erica'), db.val(7), db.blob([u8(1), 2, 3])]
	)!
	c.exec('INSERT INTO t (name) VALUES (?)', params: [db.null()])!

	rows := c.query('SELECT id, name, score, data FROM t ORDER BY id')!
	assert rows.len() == 3
	assert rows.col_index('name') == 1
	assert rows.col_index('bogus') == -1
	assert rows.rows[0].vals[1].s == 'Alice'
	assert rows.rows[0].vals[2].f == 9.5
	assert rows.rows[1].vals[3].b.len == 3
	assert rows.rows[1].vals[3].b[2] == u8(3)
	assert rows.rows[2].vals[1].kind == db.ValueKind.null
	rows.free()

	del :: c.exec('DELETE FROM t WHERE id > ?', params: [db.val(1)])!
	assert del == 2

	c.begin()!
	c.exec('INSERT INTO t (name) VALUES (?)', params: [db.val('tx')])!
	c.rollback()!
	left := c.query('SELECT COUNT(*) FROM t')!
	assert left.rows[0].vals[0].i == i64(1)
	left.free()

	c.begin()!
	c.exec('INSERT INTO t (name) VALUES (?)', params: [db.val('kept')])!
	c.commit()!
	kept := c.query('SELECT COUNT(*) FROM t')!
	assert kept.rows[0].vals[0].i == i64(2)
	kept.free()

	c.exec('NOT SQL AT ALL') or {
		assert err.msg().contains('sqlite:')
		closed := db.Conn{}
		closed.exec('SELECT 1') or {
			assert err.msg().contains('closed')
			println('conn OK')
			return
		}
		return error('exec on a closed connection did not error')
	}
	return error('exec of invalid SQL did not error')
}

// TODO: convert to W `_test.w` once we support it :)
fn main() {
	run() or { panic(err.msg()) }
}
