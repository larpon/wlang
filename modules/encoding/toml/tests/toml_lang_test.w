$import os
$import encoding.toml
$import encoding.toml.ast
$import encoding.toml.to

$load './toml_suite_helpers.w'

// Runs the toml-lang/toml-test suite (https://github.com/toml-lang/toml-test) in `testdata/toml_lang`.

// valid TOML the parser should work with, but currently does not
c_valid_exceptions :: [1]string{'do_not_remove'}
// invalid TOML the parser should fail on, but currently does not
c_invalid_exceptions :: [1]string{'do_not_remove'}
// valid TOML that parses, but the values differ
c_valid_value_exceptions :: [1]string{'do_not_remove'}

fn test_toml_lang_tomltest() {
	test_root := os.join_path(require_suite('toml_lang'), 'tests')
	test_files_file := os.join_path(test_root, 'files-toml-1.0.0')
	test_files_list := os.read_lines(test_files_file) or {
		panic('could not read "${test_files_file}": ${err.msg()}, ${c_download_hint}')
	}
	valid_test_files := []string{}
	invalid_test_files := []string{}
	for line in test_files_list {
		file := line.replace('\\', '/')
		if !file.ends_with('.toml') {
			continue
		}
		if file.starts_with('valid/') {
			valid_test_files << file
		} else if file.starts_with('invalid/') {
			invalid_test_files << file
		}
	}
	assert valid_test_files.len > 0, 'expected a list of *valid* test files'
	assert invalid_test_files.len > 0, 'expected a list of *invalid* test files'

	println('Testing ${valid_test_files.len} valid TOML files...')
	failures := []string{}
	valid := 0
	for relative_valid_test_file in valid_test_files {
		relative := relative_valid_test_file.all_after('valid/')
		valid_test_file := os.join_path(test_root, relative_valid_test_file)
		if relative in c_valid_exceptions {
			println('SKIP "${valid_test_file}" VALID EXCEPTION')
			continue
		}
		if relative in c_valid_value_exceptions {
			println('SKIP "${valid_test_file}" VALID VALUE EXCEPTION')
			continue
		}
		toml_doc := toml.parse_file(valid_test_file) or {
			failures << 'error while parsing "${valid_test_file}": ${err.msg()}'
			continue
		}
		w_json := normalize_json(to_toml_lang(toml_doc.ast.table)) or {
			failures << '"${valid_test_file}": invalid JSON conversion: ${err.msg()}'
			continue
		}
		expected_text := os.read_file('${valid_test_file.all_before_last('.')}.json') or { panic(err.msg()) }
		expected_json := normalize_json(expected_text) or { panic(err.msg()) }
		if w_json != expected_json {
			failures << '"${valid_test_file}" has different values:\n  got:      ${w_json}\n  expected: ${expected_json}'
			continue
		}
		valid++
	}
	println('${valid}/${valid_test_files.len} TOML files were parsed correctly and value checked')

	println('Testing ${invalid_test_files.len} invalid TOML files...')
	invalid := 0
	for relative_invalid_test_file in invalid_test_files {
		relative := relative_invalid_test_file.all_after('invalid/')
		invalid_test_file := os.join_path(test_root, relative_invalid_test_file)
		if relative in c_invalid_exceptions {
			println('SKIP "${invalid_test_file}" INVALID EXCEPTION')
			continue
		}
		toml.parse_file(invalid_test_file) or {
			invalid++
			continue
		}
		failures << '"${invalid_test_file}" should have failed'
	}
	println('${invalid}/${invalid_test_files.len} invalid TOML files correctly had parsing errors')
	for failure in failures {
		eprintln(failure)
	}
	assert failures.len == 0
}

// to_toml_lang returns a toml-lang compatible JSON string converted from `value`.
fn to_toml_lang(value ast.Value) string {
	match value.kind {
		.quoted {
			return '{ "type": "string", "value": ${to.json_string(value.text)} }'
		}
		.date_time {
			json_text := to.json_string(value.text).to_upper().replace(' ', 'T')
			after_t := json_text.all_after('T')
			typ := if json_text.ends_with('Z"') || after_t.contains('-') || after_t.contains('+') {
				'datetime'
			} else {
				'datetime-local'
			}
			return '{ "type": "${typ}", "value": ${json_text} }'
		}
		.date {
			return '{ "type": "date-local", "value": ${to.json_string(value.text)} }'
		}
		.time {
			return '{ "type": "time-local", "value": ${to.json_string(value.text)} }'
		}
		.bool {
			return '{ "type": "bool", "value": "${value.text}" }'
		}
		.null {
			return '{ "type": "null", "value": ${to.json_string(value.text)} }'
		}
		.number {
			if value.text.contains('inf') || value.text.contains('nan') {
				return '{ "type": "float", "value": "${value.text}" }'
			}
			if !value.text.starts_with('0x') && (value.text.contains('.') || value.text.contains_any('eE')) {
				return '{ "type": "float", "value": "${float_text(value.f64())}" }'
			}
			return '{ "type": "integer", "value": "${value.i64()}" }'
		}
		.table {
			parts := []string{}
			for key, val in value.table.values {
				parts << ' ${to.json_string(key)}: ${to_toml_lang(val)}'
			}
			return '{ ${parts.join(',')} }'
		}
		.array {
			parts := []string{}
			for val in value.array.values {
				parts << ' ${to_toml_lang(val)}'
			}
			return '[ ${parts.join(',')} ]\n'
		}
	}
	return '<error>'
}
