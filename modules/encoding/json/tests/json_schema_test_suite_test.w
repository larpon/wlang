$import mem
$import os
$import encoding.json

// Runs all `.json` files of the JSON Schema Test Suite (https://github.com/json-schema-org/JSON-Schema-Test-Suite)
// in `testdata/json_schema_test_suite` through the parser, the encoder and the struct decoder.

c_suite_dir :: '${@w.modules}/encoding/json/tests/testdata/json_schema_test_suite'
c_download_hint :: 'download the external JSON test suite with `wlang run cmd/tools/download_json_test_suites.w`'

struct SuiteFile {
	schema_url  string @[json: '$schema']
	description string @[required]
	tests       []SuiteGroup @[required]
}

struct SuiteGroup {
	description string @[required]
	comment     string
	schema      json.Any @[required]
	tests       []SuiteCase @[required]
}

struct SuiteCase {
	description string @[required]
	comment     string
	data        json.Any @[required]
	valid       bool @[required]
}

// is_any_eq returns `true` if `a` and `b` are equal JSON values.
fn is_any_eq(a json.Any, b json.Any) bool {
	if a.kind != b.kind {
		return false
	}
	match a.kind {
		.null {
			return true
		}
		.bool {
			return a.bool_value == b.bool_value
		}
		.number, .string {
			return a.text() == b.text()
		}
		.array, .map {
			if a.items.len != b.items.len {
				return false
			}
			for i, item in a.items {
				if item.key != b.items[i].key || !is_any_eq(item, b.items[i]) {
					return false
				}
			}
			return true
		}
	}
	return false
}

fn check_file(path string, al mem.Allocator) !int {
	text := os.read_file(path, al)!
	json.validate(text)!
	doc := json.parse(text, al)!
	compact := json.encode(doc.root, al)
	pretty := json.encode_pretty(doc.root, al)
	from_compact := json.parse(compact, al)!
	from_pretty := json.parse(pretty, al)!
	if !is_any_eq(doc.root, from_compact.root) || !is_any_eq(doc.root, from_pretty.root) {
		return error('values differ after encoding')
	}
	if json.encode(from_compact.root, al) != compact || json.encode_pretty(from_pretty.root, al) != pretty {
		return error('encoding is not stable')
	}
	if !path.contains('/validation/tests/') {
		return 0
	}
	suite := json.decode.<SuiteFile>(text, al)!
	cases := 0
	for group in suite.tests {
		for test_case in group.tests {
			if test_case.description == '' {
				return error('test case without description')
			}
			cases++
		}
	}
	if cases == 0 {
		return error('no test cases')
	}
	// typed values are the same as untyped ones
	groups := doc.value('tests').array()
	for i, group in suite.tests {
		if !is_any_eq(group.schema, groups[i].value('schema')) {
			return error('schema of group ${i} differs'@error)
		}
		for k, test_case in group.tests {
			expected := groups[i].value('tests[${k}]'@temp)
			if !is_any_eq(test_case.data, expected.value('data')) || test_case.valid != expected.value('valid').bool() {
				return error('test case ${k} of group ${i} differs'@error)
			}
		}
	}
	return cases
}

fn test_json_schema_test_suite() {
	assert os.is_dir(c_suite_dir), 'missing test suite "${c_suite_dir}", ${c_download_hint}'
	files := os.walk_ext(c_suite_dir, '.json')
	assert files.len > 0, 'no `.json` files in "${c_suite_dir}", ${c_download_hint}'
	failures := []string{}
	cases := 0
	checked := 0
	for path in files {
		if path.contains('/.git/') {
			continue
		}
		arena := mem.make_arena(cap: 1 << 20, grow: true)
		cases += check_file(path, arena.allocator()) or {
			failures << '"${path}": ${err.msg()}'
			0
		}
		arena.free()
		checked++
	}
	for failure in failures {
		eprintln(failure)
	}
	println('${checked - failures.len}/${checked} JSON files checked, ${cases} test cases decoded')
	assert failures.len == 0
	assert cases > 0
}
