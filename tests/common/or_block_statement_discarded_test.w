struct Box {
	v int
}

fn make(ok bool) !Box {
	if !ok {
		return error('no box')
	}
	return Box{
		v: 1
	}
}

fn arrays(ok bool) ![]u8 {
	if !ok {
		return error('no array')
	}
	return []u8{len: 2}
}

fn test_or_block_statement_discarded() {
	failed := false
	make(false) or { failed = true }
	assert failed

	failed = false
	arrays(false) or { failed = true }
	assert failed

	ran := false
	make(true) or { ran = true }
	assert !ran
	arrays(true) or { ran = true }
	assert !ran
}
