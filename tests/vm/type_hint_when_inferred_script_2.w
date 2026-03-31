struct Arr {
	cap int = 0
}

fn (a Arr) get_cap() {
	result :i64= if a.cap > 0 { a.cap } else { 2 }
}
