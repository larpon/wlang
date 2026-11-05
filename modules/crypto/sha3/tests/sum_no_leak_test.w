$import mem.leak
$import crypto.sha3

fn test_sums_free_their_digest() {
	la := leak.make_allocator()
	input := 'abc'.bytes(la.allocator())
	long_input := []u8{len: 1000, init: 7, @allocator: la.allocator()}
	sums := [
		sha3.sum512(input, la.allocator()),
		sha3.sum384(input, la.allocator()),
		sha3.sum256(long_input, la.allocator()),
		sha3.sum224(input, la.allocator()),
		sha3.keccak256(input, la.allocator()),
		sha3.keccak512(long_input, la.allocator()),
		sha3.shake128(input, 500, la.allocator()),
		sha3.shake256(long_input, 32, la.allocator()),
	]
	assert sums[2] == sha3.sum256(long_input)
	assert sums[6].len == 500
	for sum in sums {
		sum.free()
	}
	sums.free()
	input.free()
	long_input.free()
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_sum_allocates_via_context() {
	la := leak.make_allocator()
	input := 'abc'.bytes()
	push_context {
		context.@allocator = la.allocator()
		sum := sha3.sum256(input)
		assert sum.len == sha3.size_256
		sum.free()
	}
	input.free()
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_digest_free_frees_all() {
	la := leak.make_allocator()
	digest := sha3.new256(la.allocator()) or { panic(err.msg()) }
	digest.write([u8(1), 2, 3]) or { panic(err.msg()) }
	sum := digest.checksum(la.allocator())
	sum.free()
	digest.free()
	assert la.ok(), la.summary(context.temp_allocator)
}
