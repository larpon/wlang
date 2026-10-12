fn elements() u8 {
	return 4
}

ne :: $run elements()
fa := [ne + 1]int{}
assert fa.len == 5
assert fa[0] == 0
assert fa[4] == 0
