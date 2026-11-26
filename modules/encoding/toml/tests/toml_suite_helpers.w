// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os
$import encoding.json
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

fn sort_strings(a &[]string) {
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
fn canonical_json(node &json.Any) string {
	match node.kind {
		.null {
			return 'null'
		}
		.bool {
			return if node.bool_value { 'true' } else { 'false' }
		}
		.number {
			return node.text().f64().str()
		}
		.string {
			return to.json_string(node.text())
		}
		.array {
			parts := []string{}
			for item in node.items {
				parts << canonical_json(&item)
			}
			sort_strings(&parts)
			return '[${parts.join(',')}]'
		}
		.map {
			if node.items.len == 2 {
				typ := node.get('type') or { json.null }
				value := node.get('value') or { json.null }
				if typ.kind == .string && value.kind == .string {
					normalized := normalize_value(typ.text(), value.text())
					return '{"type":${to.json_string(typ.text())},"value":${to.json_string(normalized)}}'
				}
			}
			parts := []string{}
			for item in node.items {
				parts << '${to.json_string(item.key)}:${canonical_json(&item)}'
			}
			sort_strings(&parts)
			return '{${parts.join(',')}}'
		}
	}
	return ''
}

// normalize_json returns the JSON text `text` in canonical form, see `canonical_json`.
fn normalize_json(text string) !string {
	doc := json.parse(text)!
	defer {
		doc.free()
	}
	return canonical_json(&doc.root)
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
