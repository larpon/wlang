// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `db` is a, pure W, SQL DB driver agnostic, relational database layer.
//
// ```w
// $import db
//
// fn main() {
//   c := db.open(path: ':memory:') or { panic(err.msg()) }
//   defer { c.close() }
//   c.exec('CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT)') or { panic(err.msg()) }
//   c.exec('INSERT INTO t (name) VALUES (?)', params: [db.val('Alice')]) or { panic(err.msg()) }
//   rows := c.query('SELECT id, name FROM t') or { panic(err.msg()) }
//   defer { rows.free() }
//   println(rows.rows[0].vals[1].s)
// }
// ```
$import mem
$import db.sqlite

pub enum Driver {
	sqlite
	postgres
	mysql
}

pub enum ValueKind {
	null
	integer
	real
	text
	blob
}

// TODO: this should be a tagged union
pub struct Value {
	kind ValueKind
	i    i64
	f    f64
	s    string
	b    []u8
}

// val returns `Value` for `$T`, e.g. `db.val(42)`.
pub fn val(v $T) Value {
	$if $typeof(T).kind == TypeInfoKind.string {
		return Value{
			kind: .text
			s:    v
		}
	} $else $if $typeof(T).name == 'bool' {
		return Value{
			kind: .integer
			i:    if v { i64(1) } else { i64(0) }
		}
	} $else $if $typeof(T).name == 'f64' || $typeof(T).name == 'f32' {
		return Value{
			kind: .real
			f:    f64(v)
		}
	} $else $if $typeof(T).kind == TypeInfoKind.primitive {
		return Value{
			kind: .integer
			i:    i64(v)
		}
	} $else {
		$error('db.val: only primitives and `string` convert to a `db.Value`, use `db.blob` for `[]u8`')
		return Value{}
	}
}

// null returns the SQL `NULL` `Value`.
pub fn null() Value {
	return Value{
		kind: .null
	}
}

// blob returns the `Value` binding the bytes `b`.
pub fn blob(b []u8) Value {
	return Value{
		kind: .blob
		b:    b
	}
}

// Row is one result row.
pub struct Row {
	vals []Value
}

// Rows represents a DB query result. Should be release with `free()`.
pub struct Rows {
	cols      []string
	rows      []Row
	allocator mem.Allocator
}

// len returns amount of rows in the result.
pub fn (r &Rows) len() int {
	return r.rows.len
}

// col_index returns the index of the column named `name`, or `-1` if unknown.
pub fn (r &Rows) col_index(name string) int {
	i := 0
	for i < r.cols.len {
		if r.cols[i] == name {
			return i
		}
		i = i + 1
	}
	return -1
}

// free frees all memory used by `r`.
pub fn (r &Rows) free() {
	i := 0
	for i < r.rows.len {
		row :: r.rows[i]
		j := 0
		for j < row.vals.len {
			v :: row.vals[j]
			if v.kind == .text {
				r.allocator.free(v.s.str)
			} else if v.kind == .blob && v.b.data != nil {
				r.allocator.free(v.b.data)
			}
			j = j + 1
		}
		if row.vals.data != nil {
			r.allocator.free(row.vals.data)
		}
		i = i + 1
	}
	if r.rows.data != nil {
		r.allocator.free(r.rows.data)
		r.rows.data = nil
	}
	r.rows.len = 0
	i = 0
	for i < r.cols.len {
		r.allocator.free(r.cols[i].str)
		i = i + 1
	}
	if r.cols.data != nil {
		r.allocator.free(r.cols.data)
		r.cols.data = nil
	}
	r.cols.len = 0
}

// Conn represents an open database connection.
// See also: `db.open`
// See also: `close()`
pub struct Conn {
	driver    Driver
	h         &void
	allocator mem.Allocator
}

// OpenConfig configures `db.open`.
@[params]
pub struct OpenConfig {
	driver    Driver // defaults to `.sqlite`
	path      string // file path, or `':memory:'` for an in-memory SQLite database
	allocator mem.Allocator
}

@[params]
pub struct Args {
	params    []Value
	allocator mem.Allocator
}

// open opens a database connection, e.g. `db.open(path: 'app.db')`.
pub fn open(cfg OpenConfig) !Conn {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	if cfg.driver == .sqlite {
		h :: sqlite.open(cfg.path, alloc)!
		return Conn{
			driver:    .sqlite
			h:         h
			allocator: alloc
		}
	}
	return error('db: the `${cfg.driver}` driver is not implemented yet'@error)
}

// guard errors if `c` is closed or its driver has no implementation.
fn (c &Conn) guard() ! {
	if c.h == nil {
		return error('db: the connection is closed')
	}
	if c.driver != .sqlite {
		return error('db: the `${c.driver}` driver is not implemented yet'@error)
	}
}

// close closes the connection.
pub fn (c &Conn) close() {
	if c.h == nil {
		return
	}
	if c.driver == .sqlite {
		sqlite.close(c.h)
	}
	c.h = nil
}

// bind_params binds `params` to the prepared `stmt`.
fn (c &Conn) bind_params(stmt &void, params []Value, alloc mem.Allocator) ! {
	i := 0
	for i < params.len {
		v :: params[i]
		idx :: i + 1
		rc := sqlite.c_ok
		if v.kind == .null {
			rc = sqlite.bind_null(stmt, idx)
		} else if v.kind == .integer {
			rc = sqlite.bind_int64(stmt, idx, v.i)
		} else if v.kind == .real {
			rc = sqlite.bind_double(stmt, idx, v.f)
		} else if v.kind == .text {
			rc = sqlite.bind_text(stmt, idx, v.s)
		} else {
			rc = sqlite.bind_blob(stmt, idx, v.b)
		}
		if rc != sqlite.c_ok {
			return error('db: cannot bind parameter ${idx}: ${sqlite.errmsg(c.h, alloc)}'@error)
		}
		i = i + 1
	}
}

// exec runs `sql` and returns the number of affected rows.
// NOTE: Without `params:` the whole string (including `;` separated statements) runs at once.
//
// Example: `c.exec('DELETE FROM t WHERE id = ?', params: [db.val(1)])!`
pub fn (c &Conn) exec(sql string, cfg Args) !int {
	c.guard()!
	alloc :: __pick_allocator(cfg.allocator, c.allocator)
	if cfg.params.len == 0 {
		sqlite.exec(c.h, sql, alloc)!
		return sqlite.changes(c.h)
	}
	stmt :: sqlite.prepare(c.h, sql, alloc)!
	c.bind_params(stmt, cfg.params, alloc) or {
		sqlite.finalize(stmt)
		return err
	}
	rc :: sqlite.step(stmt)
	sqlite.finalize(stmt)
	if rc != sqlite.c_done && rc != sqlite.c_row {
		return error('db: exec failed (${rc}): ${sqlite.errmsg(c.h, alloc)}'@error)
	}
	return sqlite.changes(c.h)
}

// query runs `sql` and returns the result rows.
// Result rows is freed with `rows.free()`.
//
// Example: `rows := c.query('SELECT * FROM t WHERE id = ?', params: [db.val(1)])!`
pub fn (c &Conn) query(sql string, cfg Args) !Rows {
	c.guard()!
	alloc :: __pick_allocator(cfg.allocator, c.allocator)
	stmt :: sqlite.prepare(c.h, sql, alloc)!
	c.bind_params(stmt, cfg.params, alloc) or {
		sqlite.finalize(stmt)
		return err
	}
	ncols :: sqlite.column_count(stmt)
	cols := []string{cap: ncols, @allocator: alloc}
	i := 0
	for i < ncols {
		cols << sqlite.column_name(stmt, i, alloc)
		i = i + 1
	}
	rows := []Row{@allocator: alloc}
	for {
		rc :: sqlite.step(stmt)
		if rc == sqlite.c_done {
			break
		}
		if rc != sqlite.c_row {
			msg :: sqlite.errmsg(c.h, alloc)
			sqlite.finalize(stmt)
			out := Rows{
				cols:      cols
				rows:      rows
				allocator: alloc
			}
			out.free()
			return error('db: query failed (${rc}): ${msg}'@error)
		}
		vals := []Value{cap: ncols, @allocator: alloc}
		i = 0
		for i < ncols {
			vals << c.read_column(stmt, i, alloc)
			i = i + 1
		}
		rows << Row{
			vals: vals
		}
	}
	sqlite.finalize(stmt)
	return Rows{
		cols:      cols
		rows:      rows
		allocator: alloc
	}
}

// read_column returns column `col` of the current row of `stmt` as a `Value`.
fn (c &Conn) read_column(stmt &void, col int, alloc mem.Allocator) Value {
	t :: sqlite.column_type(stmt, col)
	if t == sqlite.c_type_integer {
		return Value{
			kind: .integer
			i:    sqlite.column_int64(stmt, col)
		}
	}
	if t == sqlite.c_type_float {
		return Value{
			kind: .real
			f:    sqlite.column_double(stmt, col)
		}
	}
	if t == sqlite.c_type_text {
		return Value{
			kind: .text
			s:    sqlite.column_text(stmt, col, alloc)
		}
	}
	if t == sqlite.c_type_blob {
		return Value{
			kind: .blob
			b:    sqlite.column_blob(stmt, col, alloc)
		}
	}
	return Value{
		kind: .null
	}
}

// insert_id returns the latest generated (row) id (generated by the most recent *successful* `INSERT`).
pub fn (c &Conn) insert_id() i64 {
	if c.h == nil || c.driver != .sqlite {
		return i64(0)
	}
	return sqlite.last_insert_rowid(c.h)
}

// begin starts a transaction.
pub fn (c &Conn) begin() ! {
	c.exec('BEGIN')!
}

// commit commits the current transaction.
pub fn (c &Conn) commit() ! {
	c.exec('COMMIT')!
}

// rollback rolls the current transaction back.
pub fn (c &Conn) rollback() ! {
	c.exec('ROLLBACK')!
}
