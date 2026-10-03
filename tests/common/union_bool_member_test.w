union Data {
	b bool
	i i64
}

struct Val {
	kind int
	data Data
}

fn bool_val(x bool) Val {
	return Val{kind: 1, data: Data{b: x}}
}

fn test_union_bool_member() {
	direct := Val{kind: 1, data: Data{b: true}}
	assert direct.data.b == true

	t := bool_val(true)
	f := bool_val(false)
	assert t.data.b == true
	assert f.data.b == false

	n := Val{kind: 2, data: Data{i: 42}}
	assert n.data.i == 42
}
