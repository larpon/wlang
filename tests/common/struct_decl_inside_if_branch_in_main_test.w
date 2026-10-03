struct Foo {
	val int
}

fn test_struct_decl_inside_if_branch_in_main() {
	if true {
		f := Foo{val: 5}
		assert f.val == 5
	}
}
