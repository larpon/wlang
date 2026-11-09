$import os
$import encoding.toml
$import encoding.toml.to

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'
c_toml_text :: '[[a]]
    [[a.b]]
        [a.b.c]
            d = "val0"
    [[a.b]]
        [a.b.c]
            d = "val1"
'

fn test_nested_array_of_tables() {
	toml_doc := toml.parse_text(c_toml_text) or { panic(err.msg()) }
	toml_json := to.json(toml_doc)
	out_file_json := os.read_file(os.join_path(c_testdata_dir, 'array_of_tables_array_test.txt')) or { panic(err.msg()) }
	assert toml_json == out_file_json
}
