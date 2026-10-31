c_len :: 3

enum Ek {
	aa
	bb
}

struct Pt {
	x int
}

struct LabeledPts {
	attrs [2]Pt
	name  string
}

fn test_fixed_array_str_method() {
	nums := [2]int{1, 2}
	assert nums.str() == '[1, 2]'
	println('${nums}'@temp)

	strs := [2]string{'a', 'bb'}
	assert strs.str() == "['a', 'bb']"

	sized := [c_len]int{}
	assert sized.str() == '[0, 0, 0]'

	kinds := [2]Ek{.bb, .aa}
	assert kinds.str() == '[.bb, .aa]'

	nested := [2][2]int{}
	assert nested.str() == '[[0, 0], [0, 0]]'

	pts := [2]Pt{Pt{x: 7}, Pt{x: 9}}
	println('${pts}'@temp)

	h := LabeledPts{
		name: 'h'
	}
	h.attrs[0] = Pt{x: 1}
	println('${h}'@temp)

	m := #[string][2]int{}
	m['k'] = [2]int{3, 4}
	assert m.str() == "#{'k': [3, 4]}"
}
