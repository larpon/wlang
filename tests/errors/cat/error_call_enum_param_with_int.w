enum Side {
	left
	right
}

fn flip(s Side) Side {
	return if s == .left { Side.right } else { Side.left }
}

fn main() {
	i := 0
	println(flip(i))
}
