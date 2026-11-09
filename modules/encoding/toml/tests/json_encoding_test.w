$import os
$import encoding.toml
$import encoding.toml.to

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'

fn test_parse() {
	toml_doc := toml.parse_file(os.join_path(c_testdata_dir, 'json_encoding_test.toml')) or { panic(err.msg()) }
	toml_json := to.json(toml_doc)
	out_file_json := os.read_file(os.join_path(c_testdata_dir, 'json_encoding_test.txt')) or { panic(err.msg()) }
	assert toml_json == out_file_json
}
