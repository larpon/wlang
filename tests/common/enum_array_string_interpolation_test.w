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
	a << Ek.aa
	a << Ek.bb
	assert a.str() == '[.aa, .bb]'
	println('${a}'@temp)
	println(any_of(Ek.aa, Ek.cc))

	h := KindList{
		kinds: []Ek{}
		name:  'h'
	}
	h.kinds << Ek.cc
	println('${h}'@temp)

	m := #[string]Ek{}
	m['k'] = Ek.bb
	println('${m}'@temp)

	nested := [][]Ek{}
	nested << a
	println('${nested}'@temp)
}
