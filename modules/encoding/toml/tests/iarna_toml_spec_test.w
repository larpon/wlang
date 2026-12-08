$import os
$import encoding.toml
$import encoding.toml.ast
$import encoding.toml.to

$load './toml_suite_helpers.w'

$test {
	// TODO: the `qa-*-nested-1000.toml` files recurse deeper than the VM's 256 call frames (`c_frames_max`,
	// `modules/w/bytecode/vm/vm.w`). A VM call takes ~22 KB of native stack (`VM.execute`), so the limit can not just be raised.
	backends: c, jit
}

// Runs the iarna/toml-spec-tests suite (https://github.com/iarna/toml-spec-tests) in `testdata/iarna`.
// Values of files with only a YAML representation of the expected values are currently *not* compared.

fn test_iarna_toml_spec_tests() {
	test_root := require_suite('iarna')
	failures := []string{}
	valid_test_files := os.walk_ext(os.join_path(test_root, 'values'), '.toml')
	assert valid_test_files.len > 0, 'no valid test files found in "${test_root}", ${c_download_hint}'
	println('Testing ${valid_test_files.len} valid TOML files...')
	valid := 0
	value_checked := 0
	for valid_test_file in valid_test_files {
		toml_doc := toml.parse_file(valid_test_file) or {
			failures << 'error while parsing "${valid_test_file}": ${err.msg()}'
			continue
		}
		valid++
		json_file := '${valid_test_file.all_before_last('.')}.json'
		if !os.exists(json_file) {
			continue
		}
		w_json := normalize_json(to_iarna(toml_doc.ast.table)) or {
			failures << '"${valid_test_file}": invalid JSON conversion: ${err.msg()}'
			continue
		}
		expected_text := os.read_file(json_file) or { panic(err.msg()) }
		expected_json := normalize_json(expected_text) or { panic(err.msg()) }
		if w_json != expected_json {
			failures << '"${valid_test_file}" has different values:\n  got:      ${w_json}\n  expected: ${expected_json}'
			continue
		}
		value_checked++
	}
	println('${valid}/${valid_test_files.len} TOML files were parsed correctly, ${value_checked} of them value checked')

	invalid_test_files := os.walk_ext(os.join_path(test_root, 'errors'), '.toml')
	println('Testing ${invalid_test_files.len} invalid TOML files...')
	invalid := 0
	for invalid_test_file in invalid_test_files {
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

// to_iarna_time returns `time_str` with the fraction of a second truncated to milliseconds.
fn to_iarna_time(time_str string) string {
	if !time_str.contains('.') {
		return '${time_str}.000'
	}
	date_and_time := time_str.all_before('.')
	ms := time_str.all_after('.')
	z := if ms.contains('Z') { 'Z' } else { '' }
	ms = ms.replace('Z', '')
	if ms.len > u32(3) {
		ms = ms.substr(0, 3)
	}
	return '${date_and_time}.${ms}${z}'
}

// to_iarna returns an iarna compatible JSON string converted from `value`.
fn to_iarna(value ast.Value) string {
	match value.kind {
		.quoted {
			return '{ "type": "string", "value": ${to.json_string(value.text)} }'
		}
		.date_time {
			text := value.text.to_upper().replace(' ', 'T')
			after_t := text.all_after('T')
			typ := if text.ends_with('Z') || after_t.contains('-') || after_t.contains('+') {
				'datetime'
			} else {
				'datetime-local'
			}
			return '{ "type": "${typ}", "value": "${to_iarna_time(text)}" }'
		}
		.date {
			return '{ "type": "date", "value": ${to.json_string(value.text)} }'
		}
		.time {
			return '{ "type": "time", "value": "${to_iarna_time(value.text)}" }'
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
				parts << ' ${to.json_string(key)}: ${to_iarna(val)}'
			}
			return '{ ${parts.join(',')} }'
		}
		.array {
			parts := []string{}
			for val in value.array.values {
				parts << ' ${to_iarna(val)}'
			}
			return '[ ${parts.join(',')} ]\n'
		}
	}
	return '<error>'
}
