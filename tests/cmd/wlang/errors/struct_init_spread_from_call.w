struct St {
	f1 int
	f2 string
}

fn make_st() St {
	return St{f1: 1, f2: 'x'}
}

fn main() {
	st := St{...make_st(), f1: 2}
	assert st.f1 == 2
}
