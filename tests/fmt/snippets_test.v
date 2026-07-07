import w.asserts

fn test_control_bytes_reencode_as_hex_escape() {
	asserts.expect_formatted({
		r"x := '\x1b[31mred\x1b[0m'": r"x := '\x1b[31mred\x1b[0m'"
		r"y := '\e[2J'":              r"y := '\x1b[2J'"
		r"z := '\x07bell'":           r"z := '\x07bell'"
	})!
}

fn test_wfmt_off_on() {
	asserts.expect_formatted({
		'x:=1\n// w:fmt off\ny  :=  2\nz:=3\n// w:fmt on\nw:=4': 'x := 1\n// w:fmt off\ny  :=  2\nz:=3\n// w:fmt on\nw := 4'
		'a:=1\n// w:fmt off\nb  :=  2':                          'a := 1\n// w:fmt off\nb  :=  2'
		'// w:fmt off\nx:=1\ny  :=  2':                          '// w:fmt off\nx:=1\ny  :=  2'
	})!
}

fn test_if_cond_wrapping() {
	asserts.expect_formatted({
		'if a||b {\nx:=1\n}': 'if a || b {\n\tx := 1\n}'
	})!
	asserts.expect_formatted({
		'if aa || bb || cc || dd || ee || ff || gg || hh || ii || jj || kk || ll || mm || nn || oo || pp || qq || rr || ss || tt {\nx:=1\n}': 'if aa || bb || cc || dd || ee || ff || gg || hh || ii || jj || kk || ll || mm || nn || oo || pp || qq || rr || ss\n\t|| tt {\n\tx := 1\n}'
	})!
	asserts.expect_formatted({
		'if nn == 1 || nn == 2 || nn == 3 || nn == 4 || nn == 5 || nn == 6 || nn == 7 || nn == 8 || nn == 9 || nn == 10 || nn == 11 {\nx:=1\n}': 'if nn == 1 || nn == 2 || nn == 3 || nn == 4 || nn == 5 || nn == 6 || nn == 7 || nn == 8 || nn == 9 || nn == 10\n\t|| nn == 11 {\n\tx := 1\n}'
	})!
}

fn test_map_literals() {
	asserts.expect_formatted({
		'#{1:10,2:20}':                    '#{1: 10, 2: 20}'
		'#{1:10,2:20,}':                   '#{1: 10, 2: 20}'
		'#{"a":1,"b":2}':                  "#{'a': 1, 'b': 2}"
		'#[int]int{}':                     '#[int]int{}'
		'#[string]int{}':                  '#[string]int{}'
		'#[int]int{@allocator:a.alloc()}': '#[int]int{@allocator: a.alloc()}'
	})!
}

fn test_array_literals() {
	asserts.expect_formatted({
		'[1,2,3]':                          '[1, 2, 3]'
		'[1,2,3,]':                         '[1, 2, 3]'
		'[1.0,2.0,3.0]':                    '[1.0, 2.0, 3.0]'
		'[1.0,2.0,3.0,]':                   '[1.0, 2.0, 3.0]'
		'[1.2,2.1,3.3,]':                   '[1.2, 2.1, 3.3]'
		'["42","ddd",\'yo\']':              "['42', 'ddd', 'yo']"
		'[true,false, true,   \t   false]': '[true, false, true, false]'
		'[1 + 2, 2 + 3, 3 + 3,]':           '[1 + 2, 2 + 3, 3 + 3]'
	})!
}
