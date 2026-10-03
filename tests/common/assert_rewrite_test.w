enum Color {
	red
	green
}

struct Pt {
	x int
	y int
}

calls := 0

fn next() int {
	calls++
	return calls
}

fn test_assert_rewrite() {
	assert true
	assert 5 != 6
	assert 5 == 5
	assert 4 < 5
	assert 10 > 5
	assert 10 >= 9
	assert 100 <= 999
	assert '' == ''
	assert 'monkey' != ''
	n := u8(5)
	assert n == 5
	c := Color.green
	assert c == .green
	assert c != Color.red
	p := &Pt{
		x: 1
		y: 2
	}
	assert p != nil
	assert next() == 1
	assert next() + 1 == 3
	assert [next(), 4] == [3, 4]
	assert Pt{
		x: next()
		y: 2
	} == Pt{
		x: 4
		y: 2
	}
	assert calls == 4, 'every operand is evaluated once'
	println('calls ${calls}')
}
