$import hash.fnv1a

fn test_fnv1a_sum32() {
	ahash := u32(0x10bc2abf)
	a := 'apple'
	b := fnv1a.sum32_string(a)
	c := fnv1a.sum32(a.bytes())
	d := fnv1a.sum32_bytes(a.str, int(a.len))
	assert b == ahash
	assert c == ahash
	assert d == ahash
	assert fnv1a.sum32_string('') == u32(2166136261)
	assert fnv1a.sum32_string('apples') != ahash
}

fn test_fnv1a_sum64() {
	a := 'apple'
	ahash := u64(0xf74a62a458befdbf)
	b := fnv1a.sum64_string(a)
	c := fnv1a.sum64(a.bytes())
	d := fnv1a.sum64_bytes(a.str, int(a.len))
	assert b == ahash
	assert c == ahash
	assert d == ahash
	assert fnv1a.sum64_string('') == u64(14695981039346656037)
	assert fnv1a.sum64_string('apples') != ahash
}

fn main() {
	test_fnv1a_sum32()
	test_fnv1a_sum64()
}
