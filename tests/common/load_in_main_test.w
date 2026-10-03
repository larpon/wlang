fn test_load_in_main() {
	$load './loaded.w'
	msg :: loaded()

	println(msg)
	assert msg == 'loaded'
}
