struct Person {
	name string
}

fn byte_sum(s &string) int {
	n := 0
	for b in *s {
		n += int(b)
	}
	return n
}

fn test_for_in_string_bytes() {
	n := 0
	for c in 'abc' {
		n += int(c)
	}
	assert n == 294
}

fn test_for_in_string_index_and_byte() {
	s := 'a€'
	idx := 0
	last := u8(0)
	for i, b in s {
		idx += i
		last = b
	}
	assert idx == 0 + 1 + 2 + 3
	assert last == 0xac
}

fn test_for_in_string_byte_is_u8() {
	for c in 'x' {
		assert $typeof(c).name == 'u8'
		assert c.ascii_str(context.temp_allocator) == 'x'
	}
}

fn test_for_in_string_field_and_ref() {
	nm := Person{name: 'hi'}
	n := 0
	for _, c in nm.name {
		n += int(c)
	}
	assert n == 209
	assert byte_sum(&nm.name) == 209
}

fn test_for_in_empty_string() {
	n := 0
	for _ in '' {
		n++
	}
	assert n == 0
}
