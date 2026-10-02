struct In.<$T> {
	source chan $T
}

fn emit(s In.<$T>, ar []$T) {
	for _, i in ar {
		s.source <- i
	}
}

fn from(ar []$T) In.<$T> {
	s := In.<$T>{}

	spawn emit(s, ar)

	return s
}

fn (i In.<$T>) get() $T {
	return <-i.source
}

fn test_main() {
	v := from.<int>([1]).get()

	assert v == 1
}

fn main() {
	test_main()
}
