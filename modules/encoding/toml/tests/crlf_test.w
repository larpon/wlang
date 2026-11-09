$import encoding.toml

fn test_crlf() {
	str_value := 'test string'
	toml_txt := 'crlf_string = "test string"\r\n
# Comment with CRLF is not allowed'
	toml_doc := toml.parse_text(toml_txt) or { panic(err.msg()) }
	value := toml_doc.value('crlf_string')
	assert value == toml.to_any(str_value)
	assert value.string() == str_value
}

fn test_crlf_is_parsable_just_like_lf() {
	crlf_content := '# a comment\r\ntitle = "TOML Example"\r\n[database]\r\nserver = "192.168.1.1"\r\nports = [ 8000, 8001, 8002 ]\r\n'
	for content in [crlf_content, crlf_content.replace('\r\n', '\n')] {
		res := toml.parse_text(content) or { panic(err.msg()) }
		assert res.value('title') == toml.to_any('TOML Example')
		assert res.value('database').as_map()['server'] == toml.to_any('192.168.1.1')
	}
}
