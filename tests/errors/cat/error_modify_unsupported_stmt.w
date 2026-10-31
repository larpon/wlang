fn twice(v $T) $T
$modify {
	for {
		break
	}
	return true
} {
	return v + v
}

fn main() {
	println(twice(21))
}
