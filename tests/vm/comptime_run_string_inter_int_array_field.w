struct Tally {
	name   string
	scores []int
}

fn build() string {
	scores := []int{}
	scores << 3
	scores << 9
	t := Tally{
		name:   'game'
		scores: scores
	}
	return '${t}'
}

fn main() {
	r :: $run build()
	println(r)
	assert r.len > 0
}
