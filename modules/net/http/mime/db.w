// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

c_type_count :: $run type_count() // MIME types in `db.txt`
c_ext_count :: $run ext_count() // distinct extensions in `db.txt`
c_db :: $run make_db() // MIME tables built from `db.txt`

struct DB {
	types              [c_type_count]string // known MIME types
	type_sources       [c_type_count]string
	type_exts          [c_type_count]string
	type_charsets      [c_type_count]string
	type_compressible  [c_type_count]bool
	type_content_types [c_type_count]string
	exts               [c_ext_count]string
	ext_type_indexes   [c_ext_count]int
}

struct Row {
	mime_type    string
	source       string
	compressible bool
	charset      string
	extensions   string
}

fn read_db_text(a mem.Allocator) string {
	return os.read_file('${@code.dir}/db.txt', a) or {
		panic('(${@code.file}:${@code.line}) can not read `db.txt`: ${err.msg()}')
	}
}

// read_rows returns the lines of `db.txt`, sorted by MIME type.
fn read_rows(a mem.Allocator) []Row {
	text :: read_db_text(a)
	rows := []Row{@allocator: a}
	fields := [5]string{}
	field_count := 0
	field_start := 0
	line_start := 0

	for i in 0..int(text.len) + 1 {
		c :: if i < int(text.len) { text.at(i) } else { u8(`\n`) }
		if c != u8(`|`) && c != u8(`\n`) {
			continue
		}
		if field_count < fields.len {
			fields[field_count] = raw_str(text.str + field_start, i - field_start)
		}
		field_count++
		field_start = i + 1
		if c == u8(`|`) {
			continue
		}
		line :: raw_str(text.str + line_start, i - line_start)
		line_field_count :: field_count
		line_start = i + 1
		field_count = 0
		if line.len == 0 || line.at(0) == u8(`#`) {
			continue
		}
		if line_field_count != fields.len {
			panic('(${@code.file}:${@code.line}) `db.txt` line "${line}" has ${line_field_count} fields')
		}
		if rows.len > 0 && compare_bytes(rows[rows.len - 1].mime_type, fields[0]) >= 0 {
			panic('(${@code.file}:${@code.line}) `db.txt` is not sorted at "${line}"')
		}
		rows << Row{
			mime_type:    fields[0]
			source:       fields[1]
			compressible: fields[2] == 'z'
			charset:      fields[3]
			extensions:   fields[4]
		}
	}
	return rows
}

fn map_ext_rows(rows []Row, a mem.Allocator) #[string]int {
	row_index_by_ext := #[string]int{@allocator: a}
	for i, row in rows {
		if row.extensions.len == 0 {
			continue
		}
		for ext in row.extensions.split(' ', a) {
			if ext.len > c_ext_len_max {
				panic('(${@code.file}:${@code.line}) extension "${ext}" is longer than `c_ext_len_max`')
			}
			row_index_by_ext[ext] = i
		}
	}
	return row_index_by_ext
}

fn type_count() int {
	text :: read_db_text(mem.default_allocator())
	count := 0
	is_line_start := true
	for i in 0..int(text.len) {
		c :: text.at(i)
		if is_line_start && c != u8(`\n`) && c != u8(`#`) {
			count++
		}
		is_line_start = c == u8(`\n`)
	}
	return count
}

fn ext_count() int {
	a :: mem.default_allocator()
	return map_ext_rows(read_rows(a), a).len
}

fn make_db() DB {
	a :: mem.default_allocator()
	rows :: read_rows(a)
	db := DB{}
	for i, row in rows {
		db.types[i] = row.mime_type
		db.type_sources[i] = row.source
		db.type_exts[i] = row.extensions
		db.type_charsets[i] = row.charset
		db.type_compressible[i] = row.compressible
		// text type or type with a charset is served as UTF-8
		db.type_content_types[i] = if row.charset.len > 0 || row.mime_type.starts_with('text/') {
			'${row.mime_type}; charset=utf-8'@(a)
		} else {
			row.mime_type
		}
	}
	row_index_by_ext :: map_ext_rows(rows, a)
	ext_names := []string{@allocator: a}
	for ext, _ in row_index_by_ext {
		ext_names << ext
	}
	ext_names.sort()
	for i, ext in ext_names {
		db.exts[i] = ext
		db.ext_type_indexes[i] = row_index_by_ext[ext]
	}
	return db
}
