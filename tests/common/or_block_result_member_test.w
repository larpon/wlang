struct Pair {
	a int
	b int
}

fn (p &Pair) sum() int {
	return p.a + p.b
}

fn bytes(ok bool) ![]u8 {
	if !ok {
		return error('no')
	}
	return []u8{len: 3}
}

fn name(ok bool) ?string {
	if !ok {
		return none
	}
	return 'four'
}

fn pair(ok bool) !Pair {
	if !ok {
		return error('no')
	}
	return Pair{
		a: 1
		b: 2
	}
}

fn pair_len() !int {
	return (pair(true)!).b
}

fn test_member_of_or_block_result() {
	n :: (bytes(true) or { panic(err.msg()) }).len
	assert n == 3
	m := (bytes(false) or { []u8{len: 5} }).len
	assert m == 5
}

fn test_member_of_or_block_option() {
	assert (name(true) or { 'x' }).len == 4
	assert (name(false) or { 'xy' }).len == 2
}

fn test_struct_field_and_method_of_or_block_result() {
	assert (pair(true) or { Pair{} }).a == 1
	assert (pair(false) or {
		Pair{
			a: 7
		}
	}).a == 7
	assert (pair(true) or { Pair{} }).sum() == 3
}

fn test_member_of_propagated_result() {
	assert pair_len() or { 0 } == 2
}
