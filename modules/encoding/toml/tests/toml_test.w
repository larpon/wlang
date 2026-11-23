$import os
$import encoding.toml
$import encoding.toml.to

// the complete text from the example in the official TOML project README.md:
// https://github.com/toml-lang/toml/blob/3b11f6921da7b6f5db37af039aa021fee450c091/README.md#Example
c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'

fn read_testdata(name string) string {
	return os.read_file(os.join_path(c_testdata_dir, name)) or { panic(err.msg()) }
}

fn test_toml() {
	toml_doc := toml.parse_text(read_testdata('toml_test.toml')) or { panic(err.msg()) }
	assert to.json(toml_doc) == read_testdata('toml_test.txt')
	title := toml_doc.value('title')
	assert title == toml.to_any('TOML Example')
	assert title.string() == 'TOML Example'
	database := toml_doc.value('database').as_map()
	assert database['server'].string() == '192.168.1.1'
	assert toml_doc.value('owner.name').string() == 'Tom Preston-Werner'
	assert toml_doc.value('database.server').string() == '192.168.1.1'
	database_ports := toml_doc.value('database.ports').array()
	assert database_ports[0] == toml.to_any(i64(8000))
	assert database_ports[1] == toml.to_any(i64(8001))
	assert database_ports[2] == toml.to_any(i64(8002))
	assert database_ports[0].int() == 8000
	assert toml_doc.value('database.connection_max') == toml.to_any(i64(5000))
	assert toml_doc.value('database.enabled') == toml.to_any(true)
	assert toml_doc.value('servers.alpha.ip').string() == '10.0.0.1'
	assert toml_doc.value('servers.alpha.dc').string() == 'eqdc10'
	assert toml_doc.value('servers.beta.ip').string() == '10.0.0.2'
	assert toml_doc.value('servers.beta.dc').string() == 'eqdc10'
	clients_data := toml_doc.value('clients.data').array()
	gamma_delta_array := clients_data[0].array()
	digits_array := clients_data[1].array()
	assert gamma_delta_array[0].string() == 'gamma'
	assert gamma_delta_array[1].string() == 'delta'
	assert digits_array[0].int() == 1
	assert digits_array[1].int() == 2
	clients_hosts := toml_doc.value('clients.hosts').array().as_strings()
	assert clients_hosts[0] == 'alpha'
	assert clients_hosts[1] == 'omega'
}

fn test_toml_file() {
	out_path := os.join_path(os.w_tmp_dir(), 'toml_tests_${os.getpid()}')
	test_file := os.join_path(out_path, 'toml_example.toml')
	os.mkdir_all(out_path) or { panic(err.msg()) }
	defer {
		os.rmdir_all(out_path) or {}
	}
	os.write_file(test_file, read_testdata('toml_test.toml')) or { panic(err.msg()) }
	toml_doc := toml.parse_file(test_file) or { panic(err.msg()) }
	assert to.json(toml_doc) == read_testdata('toml_test.txt')
}
