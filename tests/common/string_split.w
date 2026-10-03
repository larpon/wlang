$import mem

fn test_split() {
	arena := mem.make_arena(16 * 1024)
	a :: arena.allocator()
	defer {
		arena.free()
	}

	s := 'wlang/rocks.w:42'
	vals := s.split(':', a)
	assert vals.len == 2
	assert vals[0] == 'wlang/rocks.w'
	assert vals[1] == '42'

	s = '2026-01-01z14:02:02'
	vals = s.split('z', a)
	assert vals.len == 2
	assert vals[0] == '2026-01-01'
	assert vals[1] == '14:02:02'

	s = 'b591009694b785c5b7513d7a74588c24ab53fc01___1530207969___blue'
	vals = s.split('___', a)
	assert vals.len == 3
	assert vals[0] == 'b591009694b785c5b7513d7a74588c24ab53fc01'
	assert vals[1] == '1530207969'
	assert vals[2] == 'blue'

	s = 'lalala'
	vals = s.split('a', a)
	assert vals.len == 4
	assert vals[0] == 'l'
	assert vals[1] == 'l'
	assert vals[2] == 'l'
	assert vals[3] == ''

	s = 'awesome'
	chars := s.split('', a)
	assert chars.len == 7
	assert chars[0] == 'a'
	assert chars[1] == 'w'
	assert chars[2] == 'e'
	assert chars[3] == 's'
	assert chars[4] == 'o'
	assert chars[5] == 'm'
	assert chars[6] == 'e'

	s = 'wavy turquoise bags'
	vals = s.split(' bags', a)
	assert vals.len == 2
	assert vals[0] == 'wavy turquoise'
	assert vals[1] == ''

	s = 'aaaa'
	vals = s.split('aa', a)
	assert vals.len == 3
	assert vals[0] == ''
	assert vals[1] == ''
	assert vals[2] == ''
}

fn test_split_nth() {
	arena := mem.make_arena(16 * 1024)
	a :: arena.allocator()
	defer {
		arena.free()
	}

	one :: '1,2,3'
	assert one.split(',', a).len == 3
	assert one.split_nth(',', -1, a).len == 3
	assert one.split_nth(',', 0, a).len == 3
	assert one.split_nth(',', 1, a).len == 1
	assert one.split_nth(',', 2, a).len == 2
	assert one.split_nth(',', 10, a).len == 3

	two :: '1::2::3'
	assert two.split('::', a).len == 3
	assert two.split_nth('::', -1, a).len == 3
	assert two.split_nth('::', 0, a).len == 3
	assert two.split_nth('::', 1, a).len == 1
	assert two.split_nth('::', 2, a).len == 2
	assert two.split_nth('::', 10, a).len == 3

	three :: 'ABCDEF'
	assert three.split('', a).len == 6
	assert three.split_nth('', 3, a).len == 3
	assert three.split_nth('BC', -1, a).len == 2

	four :: ','
	assert four.split(',', a).len == 2
	assert four.split_nth('', 3, a).len == 1
	assert four.split_nth(',', -1, a).len == 2
	assert four.split_nth(',', 3, a).len == 2

	five :: ',,,0,,,,,a,,b,'
	assert five.split(',,', a).len == 5
	assert five.split_nth(',,', 3, a).len == 3
	assert five.split_nth(',', -1, a).len == 12
	assert five.split_nth(',', 3, a).len == 3

	six :: '1:2:3'
	parts := six.split_nth(':', 2, a)
	assert parts.len == 2
	assert parts[0] == '1'
	assert parts[1] == '2:3'

	seven :: '123'
	chars := seven.split_nth('', 2, a)
	assert chars.len == 2
	assert chars[0] == '1'
	assert chars[1] == '23'

	assert ''.split_nth('', 2, a).len == 0
}

fn test_split_nth_values() {
	arena := mem.make_arena(16 * 1024)
	a :: arena.allocator()
	defer {
		arena.free()
	}

	line :: 'CMD=eprintln(phase=1)'

	a0 := line.split_nth('=', 0, a)
	assert a0.len == 3
	assert a0[0] == 'CMD'
	assert a0[1] == 'eprintln(phase'
	assert a0[2] == '1)'

	a1 := line.split_nth('=', 1, a)
	assert a1.len == 1
	assert a1[0] == 'CMD=eprintln(phase=1)'

	a2 := line.split_nth('=', 2, a)
	assert a2.len == 2
	assert a2[0] == 'CMD'
	assert a2[1] == 'eprintln(phase=1)'

	a3 := line.split_nth('=', 3, a)
	assert a3.len == 3
	assert a3[0] == 'CMD'
	assert a3[1] == 'eprintln(phase'
	assert a3[2] == '1)'
}

fn test_split_lines() {
	arena := mem.make_arena(16 * 1024)
	a :: arena.allocator()
	defer {
		arena.free()
	}

	lines := 'a\nbb\n'.split('\n', a)
	assert lines.len == 3
	assert lines[0] == 'a'
	assert lines[1] == 'bb'
	assert lines[2] == ''

	assert ''.split('\n', a).len == 1
	assert 'no newline'.split('\n', a).len == 1
}

fn main() {
	test_split()
	test_split_nth()
	test_split_nth_values()
	test_split_lines()
	println('ok')
}
