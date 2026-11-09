$import encoding.toml

fn test_quoted_keys() {
	str_value := 'W rocks!'
	toml_doc := toml.parse_text('a."b.c" = "W rocks!"') or { panic(err.msg()) }
	value := toml_doc.value('a."b.c"')
	assert value == toml.to_any(str_value)
	assert value.string() == str_value
}

fn test_quoted_string_crlf() {
	toml_doc := toml.parse_text('str1 = """tcc \\\r\nabc \\\r\n123"""') or { panic(err.msg()) }
	assert toml_doc.value('str1').string() == 'tcc abc 123'
}
