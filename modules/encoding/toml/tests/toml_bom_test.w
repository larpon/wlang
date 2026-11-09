$import os
$import encoding.toml

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'

fn read_testdata(name string) string {
	return os.read_file(os.join_path(c_testdata_dir, name)) or { panic(err.msg()) }
}

fn test_toml_with_bom() {
	toml_doc := toml.parse_text(read_testdata('toml_with_utf8_bom.toml')) or { panic(err.msg()) }
	title := toml_doc.value('title')
	assert title == toml.to_any('TOML Example')
	assert title.string() == 'TOML Example'
	owner := toml_doc.value('owner').as_map()
	assert owner.value('name').string() == 'Tom Preston-Werner'
	database := toml_doc.value('database').as_map()
	assert database['server'].string() == '192.168.1.1'
	// UTF-16 and UTF-32 are not valid TOML encodings
	for name in ['toml_with_utf16_bom.toml', 'toml_with_utf32_bom.toml'] {
		toml.parse_text(read_testdata(name)) or {
			println('     ${err.msg()}')
			continue
		}
		assert false, '${name} should fail to parse'
	}
}
