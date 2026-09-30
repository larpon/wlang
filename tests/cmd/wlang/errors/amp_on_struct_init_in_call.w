struct SumRecord {
	sum int
}

fn show(h &SumRecord) {
	println(h.sum)
}

fn main() {
	show(&SumRecord{sum: 5})
}
