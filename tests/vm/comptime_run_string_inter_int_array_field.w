struct Player {
	name   string
	scores []int
}

fn build() string {
	scores := []int{}
	scores << 3
	scores << 9
	p := Player{
		name:   'game'
		scores: scores
	}
	return '${p}'
}

fn main() {
	r :: $run build()
	println(r)
	assert r.len > 0
}
