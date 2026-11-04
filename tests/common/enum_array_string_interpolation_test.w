enum Ek {
	aa
	bb
	cc
}

struct KindList {
	kinds []Ek
	name  string
}

fn any_of(expects ...Ek) string {
	return 'any of ${expects}'@temp
}

fn test_enum_array_string_interpolation() {
	a := []Ek{}
	a << .aa
	a << .bb
	assert a.str() == '[.aa, .bb]'
	println('${a}'@temp)
	println(any_of(.aa, .cc))

	h := KindList{
		kinds: []Ek{}
		name:  'h'
	}
	h.kinds << .cc
	println('${h}'@temp)

	m := #[string]Ek{}
	m['k'] = .bb
	println('${m}'@temp)

	nested := [][]Ek{}
	nested << a
	println('${nested}'@temp)
}
