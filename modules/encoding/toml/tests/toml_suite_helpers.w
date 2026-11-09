// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os
$import strings
$import encoding.toml.to

// Helpers for the tests running the external TOML test suites, `$load`ed by the `_test.w` files.

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'
c_download_hint :: 'download the external TOML test suites with `wlang run cmd/tools/download_toml_test_suites.w`'

// require_suite returns the path of the test suite directory `dir` in the test data.
fn require_suite(dir string) string {
	path := os.join_path(c_testdata_dir, dir)
	assert os.is_dir(path), 'missing test suite "${path}", ${c_download_hint}'
	return path
}

// TODO: add + use official json W module ...

// JSONNode is a parsed JSON value.
struct JSONNode {
	kind  JSONKind
	text  string // decoded string, number literal or `true`/`false`
	items []JSONNode
	keys  []string
}

enum JSONKind {
	null
	bool
	number
	string
	array
	object
}

struct JSONParser {
	src string
	pos int
}

fn (p &JSONParser) skip_space() {
	for p.pos < int(p.src.len) && (p.src[p.pos] == ` ` || p.src[p.pos] == `\n` || p.src[p.pos] == `\r` || p.src[p.pos] == `\t`) {
		p.pos++
	}
}

fn (p &JSONParser) parse_value() !JSONNode {
	p.skip_space()
	if p.pos >= int(p.src.len) {
		return error('unexpected end of JSON')
	}
	ch := p.src[p.pos]
	if ch == `{` {
		p.pos++
		node := JSONNode{
			kind: .object
		}
		p.skip_space()
		if p.src[p.pos] == `}` {
			p.pos++
			return node
		}
		for {
			p.skip_space()
			key := p.parse_value()!
			p.skip_space()
			if p.src[p.pos] != `:` {
				return error('expected `:` at ${p.pos}'@error)
			}
			p.pos++
			node.keys << key.text
			node.items << p.parse_value()!
			p.skip_space()
			if p.src[p.pos] == `,` {
				p.pos++
				continue
			}
			if p.src[p.pos] == `}` {
				p.pos++
				return node
			}
			return error('expected `,` or `}` at ${p.pos}'@error)
		}
	}
	if ch == `[` {
		p.pos++
		node := JSONNode{
			kind: .array
		}
		p.skip_space()
		if p.src[p.pos] == `]` {
			p.pos++
			return node
		}
		for {
			node.items << p.parse_value()!
			p.skip_space()
			if p.src[p.pos] == `,` {
				p.pos++
				continue
			}
			if p.src[p.pos] == `]` {
				p.pos++
				return node
			}
			return error('expected `,` or `]` at ${p.pos}'@error)
		}
	}
	if ch == `"` {
		return JSONNode{
			kind: .string
			text: p.parse_string()!
		}
	}
	start := p.pos
	for p.pos < int(p.src.len) && p.src[p.pos] != `,` && p.src[p.pos] != `}` && p.src[p.pos] != `]` && p.src[p.pos] != ` ` && p.src[p.pos] != `\n` && p.src[p.pos] != `\r` && p.src[p.pos] != `\t` {
		p.pos++
	}
	lit := p.src.substr(start, p.pos)
	if lit == 'null' {
		return JSONNode{}
	}
	if lit == 'true' || lit == 'false' {
		return JSONNode{
			kind: .bool
			text: lit
		}
	}
	return JSONNode{
		kind: .number
		text: lit
	}
}

fn (p &JSONParser) parse_hex4() !int {
	if p.pos + 4 > int(p.src.len) {
		return error('short \\u escape')
	}
	value := 0
	for i in 0..4 {
		ch := p.src[p.pos + i]
		digit := if ch >= `0` && ch <= `9` {
			int(ch - `0`)
		} else if ch >= `a` && ch <= `f` {
			int(ch - `a`) + 10
		} else if ch >= `A` && ch <= `F` {
			int(ch - `A`) + 10
		} else {
			-1
		}
		if digit < 0 {
			return error('invalid \\u escape')
		}
		value = value * 16 + digit
	}
	p.pos += 4
	return value
}

fn (p &JSONParser) parse_string() !string {
	p.pos++ // opening quote
	sb := strings.new_builder(32)
	for p.pos < int(p.src.len) {
		ch := p.src[p.pos]
		p.pos++
		if ch == `"` {
			defer {
				sb.free()
			}
			return sb.clone()
		}
		if ch != `\\` {
			sb.write_u8(ch)
			continue
		}
		esc := p.src[p.pos]
		p.pos++
		match esc {
			`n` {
				sb.write_u8(`\n`)
			}
			`t` {
				sb.write_u8(`\t`)
			}
			`r` {
				sb.write_u8(`\r`)
			}
			`b` {
				sb.write_u8(0x08)
			}
			`f` {
				sb.write_u8(0x0c)
			}
			`u` {
				code := p.parse_hex4()!
				// a UTF-16 surrogate pair
				if code >= 0xD800 && code <= 0xDBFF && p.pos + 1 < int(p.src.len) && p.src[p.pos] == `\\`
					&& p.src[p.pos + 1] == `u` {
					p.pos += 2
					low := p.parse_hex4()!
					code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
				}
				sb.write_rune(rune(code))
			}
			else {
				sb.write_u8(esc)
			}
		}
	}
	return error('unfinished JSON string')
}

fn sort_strings(a []string) {
	for i in 1..a.len {
		item := a[i]
		j := i - 1
		for j >= 0 && a[j] > item {
			a[j + 1] = a[j]
			j--
		}
		a[j + 1] = item
	}
}

fn json_child(node &JSONNode, key string) ?JSONNode {
	for i, k in node.keys {
		if k == key {
			return node.items[i]
		}
	}
	return none
}

// normalize_value returns the value of a typed toml-test value (`{"type": ..., "value": ...}`)
// in a canonical form, the toml-test runner compares these by value too.
fn normalize_value(typ string, value string) string {
	match typ {
		'float' {
			if value.contains('nan') {
				return 'nan'
			}
			if value.contains('inf') {
				return if value.starts_with('-') { '-inf' } else { 'inf' }
			}
			return value.f64().str()
		}
		'integer' {
			return value.i64().str()
		}
		'datetime', 'datetime-local', 'time-local', 'time', 'date-local', 'date' {
			// fractional seconds are compared by value
			upper := value.to_upper().replace(' ', 'T')
			if !upper.contains('.') {
				return upper
			}
			before := upper.all_before('.')
			rest := upper.all_after('.')
			digits_end := 0
			for digits_end < int(rest.len) && rest[digits_end].is_digit() {
				digits_end++
			}
			fraction := rest.substr(0, digits_end).trim_right('0')
			suffix := rest.substr(digits_end, int(rest.len))
			if fraction == '' {
				return '${before}${suffix}'
			}
			return '${before}.${fraction}${suffix}'
		}
		else {
			return value
		}
	}
}

// canonical_json returns `node` as compact JSON with sorted object keys and sorted arrays,
// like the `jq -S` sorted walk normalization V uses.
fn canonical_json(node &JSONNode) string {
	match node.kind {
		.null {
			return 'null'
		}
		.bool {
			return node.text
		}
		.number {
			return node.text.f64().str()
		}
		.string {
			return to.json_string(node.text)
		}
		.array {
			parts := []string{}
			for item in node.items {
				parts << canonical_json(&item)
			}
			sort_strings(parts)
			return '[${parts.join(',')}]'
		}
		.object {
			if node.keys.len == 2 {
				typ := json_child(node, 'type') or { JSONNode{} }
				value := json_child(node, 'value') or { JSONNode{} }
				if typ.kind == .string && value.kind == .string {
					normalized := normalize_value(typ.text, value.text)
					return '{"type":${to.json_string(typ.text)},"value":${to.json_string(normalized)}}'
				}
			}
			parts := []string{}
			for i, key in node.keys {
				parts << '${to.json_string(key)}:${canonical_json(&node.items[i])}'
			}
			sort_strings(parts)
			return '{${parts.join(',')}}'
		}
	}
	return ''
}

// normalize_json returns the JSON text `json` in canonical form, see `canonical_json`.
fn normalize_json(json string) !string {
	p := JSONParser{
		src: json
	}
	node := p.parse_value()!
	return canonical_json(&node)
}

// relative_path returns `path` relative to `root`, with `/` separators.
fn relative_path(path string, root string) string {
	return path.all_after(root).trim_left('/\\').replace('\\', '/')
}

// float_text returns the text of the float number `value` for the JSON conversions of the tests.
fn float_text(value f64) string {
	val := value.str()
	if !val.contains('.') && !val.contains('e') && val != '0' {
		return '${val}.0'
	}
	return val
}
