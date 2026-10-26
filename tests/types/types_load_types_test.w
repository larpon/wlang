fn woo() string {
	$load '../parser/loaded.w'
	return loaded()
}

fn test_load_in_fn_body() {
	$load '../parser/loaded.w'
	msg :: loaded()
	f := loaded
	assert $typeof(f).name == 'fn () string'
	assert $typeof(msg).name == 'string'
	assert msg == 'loaded'
}

fn test_load_in_other_fn_body() {
	msg :: woo()
	assert $typeof(msg).name == 'string'
	assert msg == 'loaded'
}
