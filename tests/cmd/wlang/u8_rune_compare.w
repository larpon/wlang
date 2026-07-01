// `u8`/`rune`/`int` compare by code point, matching V.
fn main() {
	c := u8(43) // ASCII `+`
	println(c == `+`)
	println(`+` == c)
	println(c == `-`)
	println(`a` < `b`)
	println(`b` > `a`)
	println(`a` != `b`)
	println(`A` == 65)
	println(65 == `A`)
	println(`A` == i64(65))
	println(`Z` > 65)
	println(u8(200) > `A`)
	s := 'A5z'
	println(s.str[0] == `A`)
	println(s.str[1] >= `0` && s.str[1] <= `9`)
	println(s.str[2] == `z`)
	r := `世`
	println(r == 19990)
}
