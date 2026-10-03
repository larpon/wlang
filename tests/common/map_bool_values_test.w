fn test_map_bool_values() {
	flags := #[string]bool{}
	flags['on'] = true
	flags['off'] = false
	assert flags['on']
	assert !flags['off']
	assert !flags['missing']

	x := flags['on']
	assert x

	ops := #[string]#[string]bool{}
	inner := #[string]bool{}
	inner['=='] = true
	ops['Foo'] = inner
	got := ops['Foo']
	assert got['==']
	assert !got['!=']
	assert ops['Foo']['==']
}
