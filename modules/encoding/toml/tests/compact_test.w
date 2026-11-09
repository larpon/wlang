$import encoding.toml

// complete text from the example in the README.md:
// https://github.com/toml-lang/toml/blob/3b11f6921da7b6f5db37af039aa021fee450c091/README.md#Example
c_toml_text :: '# This is a TOML document.
title = "TOML Example"
[owner]
name = "Tom Preston-Werner"
dob = 1979-05-27T07:32:00-08:00 # First class dates
[database]
server = "192.168.1.1"
ports = [ 8000, 8001, 8002 ]
connection_max = 5000
enabled = true
[servers]
# Indentation (tabs and/or spaces) is allowed but not required
[servers.alpha]
ip = "10.0.0.1"
dc = "eqdc10"
[servers.beta]
ip = "10.0.0.2"
dc = "eqdc10"
[clients]
data=[["gamma","delta"],[1,2]]
# Line breaks are OK when inside arrays
hosts = [
"alpha",
"omega"
]'

fn test_parse_compact_text() {
	toml_doc := toml.parse_text(c_toml_text) or { panic(err.msg()) }
	title := toml_doc.value('title')
	assert title == toml.to_any('TOML Example')
	assert title.kind == .string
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
	assert database_ports[1].int() == 8001
	assert database_ports[2].int() == 8002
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
