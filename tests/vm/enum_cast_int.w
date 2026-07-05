enum Size {
	small = 1
	medium
	big   = 500
}

enum Sign {
	neg  = -3
	zero = 0
	pos  = 7
}

fn pick(n int) Size {
	return Size(n)
}

x :: 1
e :: Size(x)
assert e == .small

assert Size(2) == .medium
assert Size(500) == .big

n := 2
s := Size(n)
assert s == .medium

assert Size(u8(1)) == .small
assert Size(i64(500)) == .big

assert Size(int(Size.big)) == .big

assert Sign(-3) == .neg
assert Sign(0) == .zero

assert pick(500) == .big

m := match Size(2) {
	.small { 'small' }
	.medium { 'medium' }
	.big { 'big' }
}
println(m)
assert m == 'medium'

println(Size(500).str())
println(Sign(7).str())
