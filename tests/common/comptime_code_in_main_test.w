$code 'fn coded() string { return "coded" }'

fn test_comptime_code_in_main() {
	msg :: coded()

	println(msg)
	assert msg == 'coded'
}
