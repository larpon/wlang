fn test_array_delete_many_and_bytestr() {
	a := [1, 2, 3, 4, 5, 6]
	a.delete_many(1, 2)
	assert a == [1, 4, 5, 6]
	a.delete_many(2, 2)
	assert a == [1, 4]
	a.delete_many(0, 0)
	assert a == [1, 4]
	a.delete_many(0, 2)
	assert a.len == 0
	s := ['a', 'b', 'c']
	s.delete_many(0, 1)
	assert s == ['b', 'c']
	b := [u8(1), 2, 3]
	assert b.bytestr().len == 3
	assert [u8(104), 105].bytestr() == 'hi'
	println('ok')
}
