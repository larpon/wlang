$import strings

fn test_strings_builder_main() {
	sb :strings.Builder= []u8{}
	sb << `H`
	sb << `i`
	sb << `!`
	assert sb.len == 3
	println(sb.len)

	sb2 := strings.Builder{}
	sb2 << `y`
	sb2 << `e`
	sb2.write_string('ah')
	sb2 << `!`
	assert sb2.len == 5
	println(sb2.len)
}
