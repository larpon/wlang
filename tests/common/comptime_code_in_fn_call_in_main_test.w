fn wee() string {
	$code 'fn coded() string { return "coded" }'
	return coded()
}

fn test_comptime_code_in_fn_call_in_main() {
	msg :: wee()

	println(msg)
	assert msg == 'coded'
}
