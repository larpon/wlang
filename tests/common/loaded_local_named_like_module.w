// `$load`ed by `method_call_on_loaded_local_named_like_module_test.w`, which imports `fieldconstmod`
struct Pool {
	items []int
}

fn (p &Pool) grab(i int) int {
	return p.items[i] + 100
}

fn grab_second() int {
	fieldconstmod := &Pool{
		items: [1, 2, 3]
	}
	return fieldconstmod.grab(1)
}
