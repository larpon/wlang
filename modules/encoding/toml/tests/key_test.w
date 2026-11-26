$import os
$import encoding.toml
$import encoding.toml.to

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'

fn test_keys() {
	toml_doc := toml.parse_file(os.join_path(c_testdata_dir, 'key_test.toml')) or { panic(err.msg()) }
	assert toml_doc.value('34-11').int() == 23
	assert toml_doc.value('1.2').int() == 3
	assert toml_doc.value('34-12.2').int() == 42
	toml_json := to.json(toml_doc)
	out_file_json := os.read_file(os.join_path(c_testdata_dir, 'key_test.txt')) or { panic(err.msg()) }
	assert toml_json == out_file_json
	toml_doc.value_opt('unknown key') or {
		assert err.msg() == 'toml: no value for key `unknown key`'
	}
	toml_doc.value_opt("'a") or {
		assert err.msg() == "toml: no value for key `'a`"
	}
}

fn test_parse_dotted_key() {
	assert toml.parse_dotted_key('') or { panic(err.msg()) } == []string{}
	assert toml.parse_dotted_key('abc') or { panic(err.msg()) } == ['abc']
	assert toml.parse_dotted_key('tube.test."test.test".h."i.j."."k"') or { panic(err.msg()) } == [
		'tube',
		'test',
		'test.test',
		'h',
		'i.j.',
		'k',
	]
	toml.parse_dotted_key("'some unclosed string") or {
		assert err.msg().starts_with('parse_dotted_key: could not parse key, missing closing string delimiter')
		return
	}
	assert false
}
