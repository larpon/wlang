$import encoding.toml

fn test_default_to() {
	default_value := 4321
	toml_doc := toml.parse_text('var = 1234') or { panic(err.msg()) }
	value := toml_doc.value('tar').default_to(toml.to_any(default_value)).int()
	assert value == default_value
}
