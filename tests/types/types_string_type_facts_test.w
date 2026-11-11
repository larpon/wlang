$test {
	backends: c, jit // TODO: too slow for the VM
}

$load './types_test_helpers.w'

fn test_string_type() {
	expect_types('a :: "a"', [TypeCheck{ident: 'a', expected_type_ident: 'string'}])
	expect_types('a :string: "a"', [TypeCheck{ident: 'a', expected_type_ident: 'string'}])
	expect_types('a :: \'a\'; b :: "b"', [
		TypeCheck{ident: 'a', expected_type_ident: 'string'},
		TypeCheck{ident: 'b', expected_type_ident: 'string'},
	])
	expect_types('ab :: "\${\'a\'}\${\'b\'}"', [TypeCheck{ident: 'ab', expected_type_ident: 'string', expected_hints: .const}])
	expect_types(r'lit :: "\${x}"', [TypeCheck{ident: 'lit', expected_type_ident: 'string'}])
}
