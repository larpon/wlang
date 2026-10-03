a :: b + 1
b :: c + 1
c :: 1

fn test_decl_order_const_chain() {
	assert a == 3
	assert b == 2
	assert c == 1
}
