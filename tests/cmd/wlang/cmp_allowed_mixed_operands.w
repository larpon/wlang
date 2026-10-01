enum Color {
	red
	green
}

struct Pt {
	x int
}

fn bit(b bool) int {
	if b {
		return 1
	}
	return 0
}

fn main() {
	words := ['b', 'a', 'ab', '', 'abc', 'B', 'aa']
	for x in words {
		for y in words {
			print('${bit(x < y)}${bit(x <= y)}${bit(x > y)}${bit(x >= y)} ')
		}
		println('')
	}
	s := 'abc'
	println('${bit(s < 'abd')} ${bit('abc' >= s)} ${bit(s > 'ab')}')
	i := i32(-1)
	u := u32(1)
	f := 1.5
	n := 1
	r := `a`
	println('${bit(i < u)} ${bit(f > n)} ${bit(n == 1.0)} ${bit(r == 97)} ${bit(u8(97) == r)}')
	println('${bit(Color.red < Color.green)} ${bit(Color.green >= Color.green)}')
	p := &Pt{x: 1}
	vp := &void(p)
	println('${bit(p != nil)} ${bit(vp == p)}')
}
