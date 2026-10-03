c :: twice(base)

fn main() {
	assert c == 84
	assert base == 42
	assert twice(seven) == 14
}

base :: seven * 6

fn twice(x int) int {
	return x + x
}

seven :: 7
