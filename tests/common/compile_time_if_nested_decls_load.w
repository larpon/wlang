$load './loaded_nested_if_decls.w'

fn main() {
	println(loaded_who())
	l :: Loaded{v: 5}
	println(l.show())
	println(l.v)
}
