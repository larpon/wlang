struct OpsTable {
	ops #[string]#[string]bool
}

fn test_map_nested_assign() {
	ops := #[string]#[string]bool{}
	ops['Foo']['=='] = true
	ops['Foo']['!='] = true
	ops['Bar']['<'] = true
	assert ops['Foo']['==']
	assert ops['Foo']['!=']
	assert ops['Bar']['<']
	assert !ops['Foo']['<']
	assert !ops['Nope']['==']

	counts := #[string]#[int]int{}
	counts['a'][1] = 10
	counts['a'][2] = 20
	counts['b'][1] = 30
	assert counts['a'][1] == 10
	assert counts['a'][2] == 20
	assert counts['b'][1] == 30
	assert counts['a'][9] == 0

	inner :: counts['a']
	assert inner[1] == 10

	counts['a'][1] = 11
	assert counts['a'][1] == 11

	h := &OpsTable{ops: #[string]#[string]bool{}}
	h.ops['Foo']['=='] = true
	h.ops['Foo']['!='] = true
	assert h.ops['Foo']['==']
	assert h.ops['Foo']['!=']
	assert !h.ops['Foo']['<']
	assert !h.ops['Bar']['==']
}
