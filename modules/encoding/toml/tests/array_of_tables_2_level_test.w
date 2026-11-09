$import os
$import encoding.toml
$import encoding.toml.to

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'
c_toml_text :: '[[albums]]
name = "Born to Run"

  [[albums.songs]]
  name = "Jungleland"

  [[albums.songs]]
  name = "Meeting Across the River"

[[albums]]
name = "Born in the USA"

  [[albums.songs]]
  name = "Glory Days"

  [[albums.songs]]
  name = "Dancing in the Dark"'

fn test_nested_array_of_tables() {
	toml_doc := toml.parse_text(c_toml_text) or { panic(err.msg()) }
	toml_json := to.json(toml_doc)
	out_file_json := os.read_file(os.join_path(c_testdata_dir, 'array_of_tables_2_level_test.txt')) or { panic(err.msg()) }
	assert toml_json == out_file_json
}
