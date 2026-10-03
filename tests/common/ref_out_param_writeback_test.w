struct Pt {
	x int
	y int
}

fn set_int(p &int) {
	*p = 42
}

fn set_bool(p &bool) {
	*p = true
}

fn set_f32(p &f32) {
	*p = 1.5
}

fn set_str_literal(p &string) {
	*p = 'hello'
}

fn set_str_allocating(p &string, s string) {
	*p = s.substr(0, 3)
}

fn split_two(line string, key &string, val &string) {
	key_end := 0
	for key_end < int(line.len) && line[key_end] != u8(32) {
		key_end = key_end + 1
	}
	*key = line.substr(0, key_end)
	*val = line.substr(key_end + 1, int(line.len))
}

fn set_twice(p &int) {
	*p = 1
	*p = 2
}

fn set_struct(p &Pt) {
	*p = Pt{
		x: 7
		y: 8
	}
}

fn set_via_helper(p &string) {
	helper_noise()
	*p = 'deep'
}

fn helper_noise() int {
	s := 'abcdef'.substr(1, 4)
	return int(s.len)
}

fn test_ref_out_param_writeback() {
	i := 0
	set_int(&i)
	assert i == 42

	b := false
	set_bool(&b)
	assert b

	f := f32(0.0)
	set_f32(&f)
	assert f == f32(1.5)

	lit := ''
	set_str_literal(&lit)
	assert lit == 'hello'

	sub := ''
	set_str_allocating(&sub, 'abcdef')
	assert sub == 'abc'

	key := ''
	val := ''
	split_two('name 1234', &key, &val)
	assert key == 'name'
	assert val == '1234'

	twice := 0
	set_twice(&twice)
	assert twice == 2

	pt := Pt{}
	set_struct(&pt)
	assert pt.x == 7
	assert pt.y == 8

	deep := ''
	set_via_helper(&deep)
	assert deep == 'deep'

	fresh := ''
	set_str_allocating(&fresh, 'xyzwv')
	got :: fresh == 'xyz'
	assert got

	println('ref out param writeback ok')
}
