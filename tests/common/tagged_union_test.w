enum Kind {
	nil_k
	int_k
	bool_k
	str_k
	enum_k
}

struct EnumPayload {
	tname string
	field string
	val   i64
}

union Data {
	i  i64
	b  bool
	s  string
	en EnumPayload
}

struct Val {
	kind Kind
	data Data
}

fn (v Val) describe() string {
	return match v.kind {
		.nil_k { 'nil' }
		.int_k { 'int ${v.data.i}' }
		.bool_k { 'bool ${v.data.b}' }
		.str_k { 'str ${v.data.s}' }
		.enum_k { '${v.data.en.tname}.${v.data.en.field}=${v.data.en.val}' }
	}
}

fn test_tagged_union() {
	nothing := Val{kind: Kind.nil_k}
	assert nothing.describe() == 'nil'

	n := Val{kind: Kind.int_k, data: Data{i: 7}}
	assert n.kind == .int_k
	assert n.data.i == 7
	assert n.describe() == 'int 7'

	yes := Val{kind: Kind.bool_k, data: Data{b: true}}
	assert yes.data.b == true
	assert yes.describe() == 'bool true'

	s := Val{kind: Kind.str_k, data: Data{s: 'hi'}}
	assert s.data.s == 'hi'
	assert s.describe() == 'str hi'

	e := Val{kind: Kind.enum_k, data: Data{en: EnumPayload{tname: 'Color', field: 'red', val: 2}}}
	assert e.data.en.tname == 'Color'
	assert e.data.en.field == 'red'
	assert e.data.en.val == 2
	assert e.describe() == 'Color.red=2'

	vals := [nothing, n, s, e]
	joined := []string{}
	for v in vals {
		joined << v.describe()
	}
	assert joined.len == 4
	assert joined[0] == 'nil'
	assert joined[1] == 'int 7'
	assert joined[2] == 'str hi'
	assert joined[3] == 'Color.red=2'
}
