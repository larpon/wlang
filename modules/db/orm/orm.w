// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `db.orm` a way to map W structs to relational database tables (using `db` module).
//
// W structs can be used as models: fields of primitive or `string` type maps to columns of the same name
// in a DB table. The table name should be the lowercase version of the struct name/ident.
//
// Valid field attributes:
// * `@[primary]` integer primary key (omitted from `INSERT` while zero).
// * `@[unique]` add UNIQUE constraint.
// * `@[skip]` leaves the field unmapped.
//
// ```w
// $import db
// $import db.orm
//
// struct User {
//   id   i64 @[primary]
//   name string
//   age  int
// }
//
// fn run() ! {
//   c := db.open(path: ':memory:')!
//   defer { c.close() }
//   orm.from.<User>(&c).create()!
//   id := orm.insert(&c, User{name: 'Will', age: 36})!
//   adults := orm.from.<User>(&c).where('age >= ?', [db.val(18)]).order_by('name').query()!
//   orm.update(&c, User{id: id, name: 'Will W', age: 37})!
//   orm.delete(&c, adults[0])!
// }
// ```
$import mem
$import strings
$import db

// Query represents a chainable query builder for the model `T`.
// Start one with `orm.from.<T>(&conn)` and release it with `free()`.
pub struct Query.<$T> {
	conn      &db.Conn
	table     string
	wher      string
	args      []db.Value
	order     string
	lim       int
	off       int
	allocator mem.Allocator
}

// from returns a new `Query` for the model `T`, e.g. `orm.from.<User>(&c)`.
pub fn from(c &db.Conn, a mem.Allocator) &Query.<$T> {
	alloc :: __pick_allocator(a, context.@allocator)
	return &Query.<T>{
		conn:       c
		table:      $typeof(T).name.to_lower(alloc)
		args:       []db.Value{@allocator: alloc}
		allocator:  alloc
		@allocator: alloc
	}
}

// free releases the query builder itself.
// NOTE: strings built while chaining stay with the query's allocator, use an arena with `from` to reclaim everything at once.
pub fn (q &Query.<$T>) free() {
	if q.args.data != nil {
		q.allocator.free(q.args.data)
	}
	q.allocator.free(q.table.str)
	q.allocator.free(q)
}

// where narrows `q` query with the SQL condition `cond` (`?` placeholders) and its values.
// where combines with `AND`: `.where('age > ?', [db.val(18)])`.
// See also: or_where
pub fn (q &Query.<$T>) where(cond string, vals []db.Value) &Query.<$T> {
	alloc :: q.allocator
	q.wher = if q.wher.len == 0 {
		cond
	} else {
		'(${q.wher}) AND (${cond})'@(alloc)
	}
	i := 0
	for i < vals.len {
		q.args << vals[i]
		i = i + 1
	}
	return q
}

// or_where widens `q` query with the SQL condition `cond`, combining with `OR`.
// See also: where
pub fn (q &Query.<$T>) or_where(cond string, vals []db.Value) &Query.<$T> {
	alloc :: q.allocator
	q.wher = if q.wher.len == 0 {
		cond
	} else {
		'(${q.wher}) OR (${cond})'@(alloc)
	}
	i := 0
	for i < vals.len {
		q.args << vals[i]
		i = i + 1
	}
	return q
}

// order_by sets the SQL `ORDER BY` expression, e.g. `.order_by('name DESC')`.
pub fn (q &Query.<$T>) order_by(expr string) &Query.<$T> {
	q.order = expr
	return q
}

// limit caps the number of returned rows.
pub fn (q &Query.<$T>) limit(n int) &Query.<$T> {
	q.lim = n
	return q
}

// offset skips the first `n` matching rows.
pub fn (q &Query.<$T>) offset(n int) &Query.<$T> {
	q.off = n
	return q
}

// cols_csv returns the mapped columns of `T` as a comma separated list.
fn (q &Query.<$T>) cols_csv(alloc mem.Allocator) string {
	b := strings.new_builder(64, alloc)
	first := true
	$for f in $typeof(T).fields {
		$if f.type.kind == TypeInfoKind.primitive || f.type.kind == TypeInfoKind.string {
			sk := false
			for attr in f.attributes {
				if attr == 'skip' {
					sk = true
				}
			}
			if !sk {
				if !first {
					b.write_string(', ')
				}
				b.write_string(f.name)
				first = false
			}
		}
	}
	out :: b.clone(alloc)
	alloc.free(b.data)
	return out
}

// build_select returns the SQL `SELECT` statement for the current chain state.
fn (q &Query.<$T>) build_select(sel string, alloc mem.Allocator) string {
	b := strings.new_builder(128, alloc)
	b.write_string('SELECT ')
	b.write_string(sel)
	b.write_string(' FROM ')
	b.write_string(q.table)
	if q.wher.len > 0 {
		b.write_string(' WHERE ')
		b.write_string(q.wher)
	}
	if q.order.len > 0 {
		b.write_string(' ORDER BY ')
		b.write_string(q.order)
	}
	if q.lim > 0 {
		lim_s :: '${q.lim}'@(alloc)
		b.write_string(' LIMIT ')
		b.write_string(lim_s)
		alloc.free(lim_s.str)
	}
	if q.off > 0 {
		off_s :: '${q.off}'@(alloc)
		b.write_string(' OFFSET ')
		b.write_string(off_s)
		alloc.free(off_s.str)
	}
	out :: b.clone(alloc)
	alloc.free(b.data)
	return out
}

// scan_row returns the model value for one result row (columns in `cols_csv` order).
fn (q &Query.<$T>) scan_row(row db.Row, alloc mem.Allocator) $T {
	o := T{}
	col := 0
	$for f in $typeof(T).fields {
		$if f.type.kind == TypeInfoKind.primitive || f.type.kind == TypeInfoKind.string {
			sk := false
			for attr in f.attributes {
				if attr == 'skip' {
					sk = true
				}
			}
			if !sk {
				o.$(f.name) = __from_value(o.$(f.name), row.vals[col], alloc)
				col = col + 1
			}
		}
	}
	return o
}

// query runs the built `SELECT` and returns the resulting rows mapped to `T` values.
// String fields are copies made via `a` or `context.@allocator`.
pub fn (q &Query.<$T>) query(a mem.Allocator) ![]T {
	alloc :: __pick_allocator(a, context.@allocator)
	csv :: q.cols_csv(alloc)
	sql :: q.build_select(csv, alloc)
	alloc.free(csv.str)
	rows := q.conn.query(sql, params: q.args, allocator: alloc)!
	alloc.free(sql.str)
	out := []T{cap: rows.rows.len, @allocator: alloc}
	i := 0
	for i < rows.rows.len {
		out << q.scan_row(rows.rows[i], alloc)
		i = i + 1
	}
	rows.free()
	return out
}

// first returns the first matching row, or an error if nothing matches.
// TODO: use ? here...
pub fn (q &Query.<$T>) first(a mem.Allocator) !T {
	q.lim = 1
	found := q.query(a)!
	if found.len == 0 {
		return error('db.orm: no `${q.table}` row matches the query'@error)
	}
	return found[0]
}

// count returns the number of matching rows.
pub fn (q &Query.<$T>) count(a mem.Allocator) !i64 {
	alloc :: __pick_allocator(a, context.@allocator)
	sql :: q.build_select('COUNT(*)', alloc)
	rows := q.conn.query(sql, params: q.args, allocator: alloc)!
	alloc.free(sql.str)
	n :: rows.rows[0].vals[0].i
	rows.free()
	return n
}

// delete deletes all matching rows and returns how many were deleted.
// NOTE: a `Query` without `where` deletes every row of the table.
pub fn (q &Query.<$T>) delete(a mem.Allocator) !int {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(64, alloc)
	b.write_string('DELETE FROM ')
	b.write_string(q.table)
	if q.wher.len > 0 {
		b.write_string(' WHERE ')
		b.write_string(q.wher)
	}
	sql :: b.clone(alloc)
	alloc.free(b.data)
	n :: q.conn.exec(sql, params: q.args)!
	alloc.free(sql.str)
	return n
}

// create_sql returns the `CREATE TABLE` statement for the model `T`.
pub fn (q &Query.<$T>) create_sql(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(128, alloc)
	b.write_string('CREATE TABLE IF NOT EXISTS ')
	b.write_string(q.table)
	b.write_string(' (')
	first := true
	$for f in $typeof(T).fields {
		$if f.type.kind == TypeInfoKind.primitive || f.type.kind == TypeInfoKind.string {
			sk := false
			pk := false
			uniq := false
			for attr in f.attributes {
				if attr == 'skip' {
					sk = true
				}
				if attr == 'primary' {
					pk = true
				}
				if attr == 'unique' {
					uniq = true
				}
			}
			if !sk {
				if !first {
					b.write_string(', ')
				}
				b.write_string(f.name)
				$if f.type.kind == TypeInfoKind.string {
					b.write_string(' TEXT')
				} $else $if f.type.name == 'f64' || f.type.name == 'f32' {
					b.write_string(' REAL')
				} $else {
					b.write_string(' INTEGER')
				}
				if pk {
					b.write_string(' PRIMARY KEY')
				}
				if uniq {
					b.write_string(' UNIQUE')
				}
				first = false
			}
		}
	}
	b.write_string(')')
	out :: b.clone(alloc)
	alloc.free(b.data)
	return out
}

// create creates the table for the model `T` if it does not exist yet.
pub fn (q &Query.<$T>) create(a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	sql :: q.create_sql(alloc)
	q.conn.exec(sql)!
	alloc.free(sql.str)
}

// drop drops the table for the model `T` if it exists.
pub fn (q &Query.<$T>) drop(a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	sql :: 'DROP TABLE IF EXISTS ${q.table}'@(alloc)
	q.conn.exec(sql)!
	alloc.free(sql.str)
}

// insert adds `v` as a new row and returns the generated row id.
// If zero `@[primary]` field is given the database assigns the id.
pub fn insert(c &db.Conn, v $T, a mem.Allocator) !i64 {
	alloc :: __pick_allocator(a, context.@allocator)
	cols := strings.new_builder(64, alloc)
	ph := strings.new_builder(16, alloc)
	vals := []db.Value{@allocator: alloc}
	first := true
	$for f in $typeof(T).fields {
		$if f.type.kind == TypeInfoKind.primitive || f.type.kind == TypeInfoKind.string {
			sk := false
			pk := false
			for attr in f.attributes {
				if attr == 'skip' {
					sk = true
				}
				if attr == 'primary' {
					pk = true
				}
			}
			if !sk {
				fv :: db.val(v.$(f.name))
				omit :: pk && fv.kind == db.ValueKind.integer && fv.i == i64(0)
				if !omit {
					if !first {
						cols.write_string(', ')
						ph.write_string(', ')
					}
					cols.write_string(f.name)
					ph.write_string('?')
					vals << fv
					first = false
				}
			}
		}
	}
	tname :: $typeof(T).name.to_lower(alloc)
	cols_s :: cols.clone(alloc)
	ph_s :: ph.clone(alloc)
	alloc.free(cols.data)
	alloc.free(ph.data)
	sql :: 'INSERT INTO ${tname} (${cols_s}) VALUES (${ph_s})'@(alloc)
	alloc.free(tname.str)
	alloc.free(cols_s.str)
	alloc.free(ph_s.str)
	c.exec(sql, params: vals)!
	alloc.free(sql.str)
	if vals.data != nil {
		alloc.free(vals.data)
	}
	return c.insert_id()
}

// update updates all mapped fields of `v` to the equivalent row (`@[primary]` field) and returns the number of affected rows.
pub fn update(c &db.Conn, v $T, a mem.Allocator) !int {
	alloc :: __pick_allocator(a, context.@allocator)
	sets := strings.new_builder(64, alloc)
	vals := []db.Value{@allocator: alloc}
	pk_name := ''
	pk_val := db.null()
	first := true
	$for f in $typeof(T).fields {
		$if f.type.kind == TypeInfoKind.primitive || f.type.kind == TypeInfoKind.string {
			sk := false
			pk := false
			for attr in f.attributes {
				if attr == 'skip' {
					sk = true
				}
				if attr == 'primary' {
					pk = true
				}
			}
			if !sk {
				fv :: db.val(v.$(f.name))
				if pk {
					pk_name = f.name
					pk_val = fv
				} else {
					if !first {
						sets.write_string(', ')
					}
					sets.write_string(f.name)
					sets.write_string(' = ?')
					vals << fv
					first = false
				}
			}
		}
	}
	if pk_name.len == 0 {
		tn :: $typeof(T).name
		alloc.free(sets.data)
		return error('db.orm: `${tn}` has no `@[primary]` field to update by'@error)
	}
	vals << pk_val
	tname :: $typeof(T).name.to_lower(alloc)
	sets_s :: sets.clone(alloc)
	alloc.free(sets.data)
	sql :: 'UPDATE ${tname} SET ${sets_s} WHERE ${pk_name} = ?'@(alloc)
	alloc.free(tname.str)
	alloc.free(sets_s.str)
	n :: c.exec(sql, params: vals)!
	alloc.free(sql.str)
	if vals.data != nil {
		alloc.free(vals.data)
	}
	return n
}

// delete deletes the row `v` and returns the number of affected rows.
pub fn delete(c &db.Conn, v $T, a mem.Allocator) !int {
	alloc :: __pick_allocator(a, context.@allocator)
	pk_name := ''
	pk_val := db.null()
	$for f in $typeof(T).fields {
		$if f.type.kind == TypeInfoKind.primitive || f.type.kind == TypeInfoKind.string {
			pk := false
			for attr in f.attributes {
				if attr == 'primary' {
					pk = true
				}
			}
			if pk {
				pk_name = f.name
				pk_val = db.val(v.$(f.name))
			}
		}
	}
	if pk_name.len == 0 {
		tn :: $typeof(T).name
		return error('db.orm: `${tn}` has no `@[primary]` field to delete by'@error)
	}
	tname :: $typeof(T).name.to_lower(alloc)
	sql :: 'DELETE FROM ${tname} WHERE ${pk_name} = ?'@(alloc)
	alloc.free(tname.str)
	n :: c.exec(sql, params: [pk_val])!
	alloc.free(sql.str)
	return n
}

fn __from_value(cur $F, v db.Value, alloc mem.Allocator) $F {
	$if $typeof(F).kind == TypeInfoKind.string {
		return v.s.clone(alloc)
	} $else $if $typeof(F).name == 'bool' {
		return v.i != i64(0)
	} $else $if $typeof(F).name == 'f64' {
		return v.f
	} $else $if $typeof(F).name == 'f32' {
		return f32(v.f)
	} $else $if $typeof(F).name == 'i64' {
		return v.i
	} $else $if $typeof(F).name == 'int' {
		return int(v.i)
	} $else $if $typeof(F).name == 'i32' {
		return i32(v.i)
	} $else $if $typeof(F).name == 'i16' {
		return i16(v.i)
	} $else $if $typeof(F).name == 'i8' {
		return i8(v.i)
	} $else $if $typeof(F).name == 'u64' {
		return u64(v.i)
	} $else $if $typeof(F).name == 'u32' {
		return u32(v.i)
	} $else $if $typeof(F).name == 'u16' {
		return u16(v.i)
	} $else $if $typeof(F).name == 'u8' {
		return u8(v.i)
	} $else $if $typeof(F).name == 'usize' {
		return usize(v.i)
	} $else $if $typeof(F).name == 'isize' {
		return isize(v.i)
	} $else {
		return cur
	}
}

$load './migrate.w'
