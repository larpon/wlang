// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import db
$import db.orm

struct Account {
	id   i64 @[primary]
	name string
}

fn table_gone(c &db.Conn) bool {
	rows := c.query('SELECT * FROM account') or { return true }
	rows.free()
	return false
}

fn run() ! {
	c := db.open(path: ':memory:')!
	defer {
		c.close()
	}

	migs := [
		orm.Migration{name: '001_create_account', up: orm.from.<Account>(&c).create_sql(), down: 'DROP TABLE account'},
		orm.Migration{name: '002_seed_account', up: 'INSERT INTO account (name) VALUES (\'ada\'); INSERT INTO account (name) VALUES (\'grace\')', down: 'DELETE FROM account'},
	]

	m := orm.make_migrator(&c)
	assert m.migrate(migs)! == 2
	assert m.applied('001_create_account')!
	assert m.applied('002_seed_account')!
	assert !m.applied('003_bogus')!
	assert m.migrate(migs)! == 0 // already applied
	assert orm.from.<Account>(&c).count()! == i64(2)

	assert m.rollback(migs)! == 2 // undo batch
	assert !m.applied('001_create_account')!
	assert table_gone(&c)

	// apply as new batch
	assert m.migrate(migs)! == 2
	assert orm.from.<Account>(&c).count()! == i64(2)

	more := [
		migs[0],
		migs[1],
		orm.Migration{name: '003_add_flag', up: 'ALTER TABLE account ADD COLUMN flag INTEGER', down: 'ALTER TABLE account DROP COLUMN flag'},
	]
	assert m.migrate(more)! == 1
	assert m.rollback(more)! == 1
	assert m.applied('001_create_account')!
	assert !m.applied('003_add_flag')!
	assert orm.from.<Account>(&c).count()! == i64(2)

	// failed migration roll back whole batch
	bad := [orm.Migration{name: '004_broken', up: 'THIS IS NOT SQL', down: ''}]
	failed := false
	m.migrate(bad) or {
		bmsg :: err.msg()
		assert bmsg.contains('004_broken')
		failed = true
	}
	if !failed {
		return error('broken migration did not error')
	}
	assert !m.applied('004_broken')!
	println('migrate OK')
}

// TODO: convert to W `_test.w` once we support it :)
fn main() {
	run() or { panic(err.msg()) }
}
