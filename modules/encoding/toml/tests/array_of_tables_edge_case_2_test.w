$import os
$import encoding.toml
$import encoding.toml.to

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'

fn test_parse() {
	toml_doc := toml.parse_file(os.join_path(c_testdata_dir, 'array_of_tables_edge_case_2_test.toml')) or { panic(err.msg()) }
	toml_json := to.json(toml_doc)
	out_file_json := os.read_file(os.join_path(c_testdata_dir, 'array_of_tables_edge_case_2_test.txt')) or { panic(err.msg()) }
	assert toml_json == out_file_json
}
