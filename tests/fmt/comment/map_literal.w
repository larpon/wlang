// w:fmt off
fn f(m #[string]int) int {
	return m.len
}

m := #{
	'a':1 // trailing a
	'b':2

	// after blank
	'c': 3
	/* block */
	'd': 4
}
x := f(#{
	'a': 1
	// in call
	'b':2
})
println(m.len + x)
