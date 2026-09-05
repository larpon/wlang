$import flag

fn main() {
	m := flag.to_struct.<int>(['-x'], skip: 0) or { panic(err.msg()) }
	println(m.res)
}
