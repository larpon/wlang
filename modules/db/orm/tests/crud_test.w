// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import db
$import db.orm

struct User {
	id    i64 @[primary]
	name  string
	age   int
	score f64
	admin bool
	notes string @[skip]
}

struct Tag {
	id    i64 @[primary]
	label string @[unique]
}

fn run() ! {
	c := db.open(path: ':memory:')!
	defer {
		c.close()
	}

	ddl := orm.from.<User>(&c)
	sql :: ddl.create_sql()
	assert sql.contains('CREATE TABLE IF NOT EXISTS user')
	assert sql.contains('id INTEGER PRIMARY KEY')
	assert sql.contains('name TEXT')
	assert sql.contains('score REAL')
	assert sql.contains('admin INTEGER')
	assert !sql.contains('notes')
	ddl.create()!
	ddl.free()
	orm.from.<Tag>(&c).create()!

	id1 :i64: orm.insert(&c, User{name: 'Alice', age: 36, score: 9.5, admin: true, notes: 'unmapped'})!
	assert id1 == i64(1)
	id2 :i64: orm.insert(&c, User{name: 'Erica', age: 45, score: 8.0})!
	orm.insert(&c, User{name: 'Joan', age: 17, score: 5.5})!
	orm.insert(&c, Tag{label: 'w'})!

	adults :[]User: orm.from.<User>(&c).where('age >= ?', [db.val(18)]).order_by('name').query()!
	assert adults.len == 2
	assert adults[0].name == 'Alice'
	assert adults[0].admin
	assert adults[0].score == 9.5
	assert adults[0].notes == ''
	assert adults[1].name == 'Erica'
	assert adults[1].id == id2

	assert orm.from.<User>(&c).count()! == i64(3)
	assert orm.from.<User>(&c).where('age > ?', [db.val(100)]).count()! == i64(0)

	either :[]User: orm.from.<User>(&c).where('name = ?', [db.val('Alice')]).or_where('name = ?', [db.val('Joan')]).order_by('age DESC').query()!
	assert either.len == 2
	assert either[0].name == 'Alice'

	paged :[]User: orm.from.<User>(&c).order_by('age').limit(1).offset(1).query()!
	assert paged.len == 1
	assert paged[0].name == 'Alice'

	orm.update(&c, User{id: id1, name: 'Alice Clover', age: 37, score: 9.9, admin: true})!
	first :User: orm.from.<User>(&c).where('id = ?', [db.val(id1)]).first()!
	assert first.name == 'Alice Clover'
	assert first.age == 37

	orm.from.<User>(&c).where('id = ?', [db.val(-1)]).first() or {
		assert err.msg().contains('no `user` row')
		ndel :: orm.delete(&c, adults[1])!
		assert ndel == 1
		assert orm.from.<User>(&c).count()! == i64(2)
		nd2 :: orm.from.<User>(&c).where('age < ?', [db.val(18)]).delete()!
		assert nd2 == 1
		assert orm.from.<User>(&c).count()! == i64(1)
		orm.from.<Tag>(&c).drop()!
		c.query('SELECT * FROM tag') or {
			println('crud OK')
			return
		}
		return error('query of a dropped table did not error')
	}
	return error('first without a match did not error')
}

// TODO: convert to W `_test.w` once we support it :)
fn main() {
	run() or { panic(err.msg()) }
}
