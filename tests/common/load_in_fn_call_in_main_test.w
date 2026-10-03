fn wee() string {
	$load './loaded.w'
	return loaded()
}

fn test_load_in_fn_call_in_main() {
	msg :: wee()

	println(msg)
	assert msg == 'loaded'
}
