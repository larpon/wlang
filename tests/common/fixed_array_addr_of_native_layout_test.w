fn bump(p &int) {
	p[0] = 100
	p[1] = 200
}

fn test_fixed_array_addr_of_native_layout() {
	v := 7
	w := 9
	fa := [2]&int{&v, &w}
	pfa :: &u64(&fa)
	println(pfa[0] == u64(usize(fa[0])))
	println(pfa[1] == u64(usize(fa[1])))
	println(*fa[0] + *fa[1])

	sa := [2]int{7, 9}
	psa :: &int(&sa)
	println(psa[0])
	println(psa[1])
	bump(&int(&sa))
	println(sa[0])
	println(sa[1])
}
