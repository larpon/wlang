struct Pair {
	fa [2]int
}

fn main() {
	p := Pair{}
	p.fa << 3
	println(p.fa[0])
}
