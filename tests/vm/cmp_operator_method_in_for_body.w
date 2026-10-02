struct Num {
	v int
}

struct Pair {
	a Num
	b Num
}

fn (x &Num) == (y &Num) bool {
	return x.v == y.v
}

fn (x Num) split() Pair {
	return Pair{
		a: Num{
			v: x.v / 2
		}
		b: Num{
			v: x.v % 2
		}
	}
}

fn main() {
	nums := [
		Num{v: 4},
		Num{v: 7},
	]
	halves := [
		Num{v: 2},
		Num{v: 3},
	]
	for i, a in nums {
		q := a.split().a
		assert q == halves[i]
		assert !(q != halves[i])
	}
}
