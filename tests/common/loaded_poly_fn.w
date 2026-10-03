fn tripled(v $T) $T {
	return v + v + v
}

fn loaded_comp() int {
	return tripled(7)
}
