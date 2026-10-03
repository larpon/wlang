$load './loaded.w'

fn test_load_call_loaded_in_main() {
	msg :: loaded()

	println(msg)
	assert msg == 'loaded'
}
