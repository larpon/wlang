$import os
$import encoding.toml
$import encoding.toml.to

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'
c_toml_table_text :: '
[[products]]
name = "Hammer"
sku = 738594937

[[products]]  # empty table within the array

[[products]]
name = "Nail"
sku = 284758393

color = "gray"'

fn test_tables() {
	toml_doc := toml.parse_text(c_toml_table_text) or { panic(err.msg()) }
	toml_json := to.json(toml_doc)
	out_file_json := os.read_file(os.join_path(c_testdata_dir, 'array_of_tables_1_level_test.txt')) or { panic(err.msg()) }
	assert toml_json == out_file_json
}
