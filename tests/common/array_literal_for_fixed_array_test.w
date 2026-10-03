struct Quad {
	octets [4]u8
	name   string
}

union Pair {
	both [2]int
}

alias Trip = [3]int

struct Wrap {
	t Trip
}

fn first(q [4]u8) u8 {
	return q[0]
}

fn test_array_literal_for_fixed_array() {
	q := Quad{
		octets: [127, 0, 0, 1]
		name:   'ip'
	}
	assert q.octets[0] == 127
	assert q.octets[3] == 1

	short := Quad{
		octets: [1, 2]
	}
	assert short.octets[1] == 2
	assert short.octets[3] == 0

	h := &Quad{
		octets: [8, 8, 4, 4]
	}
	assert h.octets[2] == 4

	p := Pair{
		both: [3, 4]
	}
	assert p.both[1] == 4

	wr := Wrap{
		t: [7, 8, 9]
	}
	assert wr.t[2] == 9

	assert first([9, 8, 7, 6]) == 9

	l :[4]u8: [1, 2]
	assert l[1] == 2
	assert l[3] == 0
	println('${q.octets[0]} ${short.octets[3]} ${h.octets[2]} ${p.both[1]} ${wr.t[2]} ${first([9, 8, 7, 6])} ${l[3]}')
}
