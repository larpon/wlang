$import os
$import encoding.toml

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'

fn test_large_file() {
	toml_file := os.join_path(c_testdata_dir, 'large_toml_file', 'large_toml_file_test.toml')
	assert os.exists(toml_file), 'missing "${toml_file}", download the external TOML test suites with `cmd/wlang run cmd/tools/download_toml_test_suites.w`'
	println('Testing parsing of large (${os.file_size(toml_file)} bytes) "${toml_file}"...')
	toml.parse_file(toml_file) or { panic(err.msg()) }
}
