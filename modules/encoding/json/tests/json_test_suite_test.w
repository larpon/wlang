$import os
$import encoding.json

// Runs the parsing tests of JSONTestSuite (https://github.com/nst/JSONTestSuite) in `testdata/json_test_suite`.
// The `y_` files must parse and the `n_` files must not.
// The `i_` files may do either, but must not crash.

c_parsing_dir :: '${@w.modules}/encoding/json/tests/testdata/json_test_suite/test_parsing'
c_download_hint :: 'download the external JSON test suites with `wlang run cmd/tools/download_json_test_suites.w`'

fn test_json_test_suite() {
	assert os.is_dir(c_parsing_dir), 'missing test suite "${c_parsing_dir}", ${c_download_hint}'
	files := os.ls(c_parsing_dir) or { panic(err.msg()) }
	failures := []string{}
	checked := 0
	for file in files {
		if !file.ends_with('.json') {
			continue
		}
		text := os.read_file(os.join_path(c_parsing_dir, file)) or { panic(err.msg()) }
		is_parsed := true
		doc := json.parse(text) or {
			is_parsed = false
			json.Doc{}
		}
		if is_parsed {
			doc.free()
		}
		is_valid := true
		json.validate(text) or { is_valid = false }
		if is_parsed != is_valid {
			failures << '${file}: `parse` and `validate` differ'
		} else if file.starts_with('y_') && !is_parsed {
			failures << '${file}: valid JSON was rejected'
		} else if file.starts_with('n_') && is_parsed {
			failures << '${file}: invalid JSON was accepted'
		}
		checked++
	}
	for failure in failures {
		eprintln(failure)
	}
	println('${checked - failures.len}/${checked} JSON parsing tests passed')
	assert checked > 0
	assert failures.len == 0
}
