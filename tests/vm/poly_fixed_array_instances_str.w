struct Box.<$T> {
	v $T
}

fn main() {
	a := [2]Box.<int>{Box.<int>{v: 1}, Box.<int>{v: 2}}
	b := [2]Box.<f64>{Box.<f64>{v: 1.5}, Box.<f64>{v: 2.5}}
	println(a)
	println(b)
	da := [Box.<int>{v: 3}, Box.<int>{v: 4}]
	db := [Box.<f64>{v: 3.5}]
	println(da)
	println(db)
}
