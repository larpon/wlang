fn f(v $T) $T
$modify {
	U = int
} {
	return v
}

fn main() {
	println(f(1))
}
