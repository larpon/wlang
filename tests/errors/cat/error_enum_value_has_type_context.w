enum Side {
	left
	right
}

@[params]
struct PlaceConfig {
	side Side
}

fn place(cfg PlaceConfig) Side {
	return cfg.side
}

fn main() {
	println(place(side: Side.right))
}
