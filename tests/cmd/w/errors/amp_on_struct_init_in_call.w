struct Holder {
	sum int
}

fn show(h &Holder) {
	println(h.sum)
}

fn main() {
	show(&Holder{sum: 5})
}
