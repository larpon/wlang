// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Schema migrations.
//
// ```w
// migs := [
//   orm.Migration{
//     name: '001_create_user'
//     up:   orm.from.<User>(&c).create_sql()
//     down: 'DROP TABLE user'
//   },
// ]
// m := orm.make_migrator(&c)
// applied := m.migrate(migs)!
// ```
$import mem
$import db

// Migration represents one, ordered schema change.
// `up` apply changes
// `down` undoes the change
//
// `up` and `down` may contain several `;` separated SQL statements.
pub struct Migration {
	name string
	up   string
	down string
}

pub struct Migrator {
	conn &db.Conn
}

// make_migrator returns a `Migrator` for the connection `c`.
pub fn make_migrator(c &db.Conn) Migrator {
	return Migrator{
		conn: c
	}
}

// rollback_tx rolls the current transaction back, ignoring any errors.
fn (m &Migrator) rollback_tx() {
	m.conn.rollback() or {}
}

// ensure_table creates a `_migrations` table if needed.
fn (m &Migrator) ensure_table() ! {
	m.conn.exec('CREATE TABLE IF NOT EXISTS _migrations (name TEXT PRIMARY KEY, batch INTEGER)')!
}

// last_batch returns the highest applied batch number, or `0` if none.
fn (m &Migrator) last_batch(alloc mem.Allocator) !i64 {
	rows := m.conn.query('SELECT COALESCE(MAX(batch), 0) FROM _migrations', allocator: alloc)!
	n :: rows.rows[0].vals[0].i
	rows.free()
	return n
}

// applied returns `true` if the migration `name` has been applied.
pub fn (m &Migrator) applied(name string, a mem.Allocator) !bool {
	alloc :: __pick_allocator(a, context.@allocator)
	m.ensure_table()!
	rows := m.conn.query('SELECT COUNT(*) FROM _migrations WHERE name = ?',
		params:    [db.val(name)]
		allocator: alloc
	)!
	n :: rows.rows[0].vals[0].i
	rows.free()
	return n > i64(0)
}

// migrate migrates every pending migration of `migs` in order, as one batch and one transaction then returns
// how many migrations were run.
pub fn (m &Migrator) migrate(migs []Migration, a mem.Allocator) !int {
	alloc :: __pick_allocator(a, context.@allocator)
	m.ensure_table()!
	batch :: m.last_batch(alloc)! + i64(1)
	m.conn.begin()!
	count := 0
	i := 0
	for i < migs.len {
		mg :: migs[i]
		i = i + 1
		done := m.applied(mg.name, alloc) or {
			m.rollback_tx()
			return err
		}
		if done {
			continue
		}
		m.conn.exec(mg.up) or {
			m.rollback_tx()
			msg :: err.msg()
			return error('db.orm: migration `${mg.name}` failed: ${msg}'@error)
		}
		m.conn.exec('INSERT INTO _migrations (name, batch) VALUES (?, ?)',
			params: [db.val(mg.name), db.val(batch)]
		) or {
			m.rollback_tx()
			return err
		}
		count = count + 1
	}
	m.conn.commit()!
	return count
}

// rollback rolss back (undoes) the most recent batch (`migs` in reverse order) and returns how many migrations were rolled back.
pub fn (m &Migrator) rollback(migs []Migration, a mem.Allocator) !int {
	alloc :: __pick_allocator(a, context.@allocator)
	m.ensure_table()!
	batch :: m.last_batch(alloc)!
	if batch == i64(0) {
		return 0
	}
	m.conn.begin()!
	count := 0
	i := migs.len - 1
	for i >= 0 {
		mg :: migs[i]
		i = i - 1
		rows := m.conn.query('SELECT COUNT(*) FROM _migrations WHERE name = ? AND batch = ?',
			params:    [db.val(mg.name), db.val(batch)]
			allocator: alloc
		) or {
			m.rollback_tx()
			return err
		}
		in_batch :: rows.rows[0].vals[0].i > i64(0)
		rows.free()
		if !in_batch {
			continue
		}
		m.conn.exec(mg.down) or {
			m.rollback_tx()
			msg :: err.msg()
			return error('db.orm: rolling back `${mg.name}` failed: ${msg}'@error)
		}
		m.conn.exec('DELETE FROM _migrations WHERE name = ?', params: [db.val(mg.name)]) or {
			m.rollback_tx()
			return err
		}
		count = count + 1
	}
	m.conn.commit()!
	return count
}
