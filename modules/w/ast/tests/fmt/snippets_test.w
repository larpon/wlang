$load './fmt_test_helpers.w'

fn test_string_escapes_are_echoed_as_written() {
	expect_formatted(#{
		r"x := '\x1b[31mred\x1b[0m'": r"x := '\x1b[31mred\x1b[0m'"
		r"y := '\e[2J'": r"y := '\e[2J'"
		r"z := '\x07bell'": r"z := '\x07bell'"
		r"a := '\xda\x46'": r"a := '\xda\x46'"
		r"b := 'Grüße \xff'": r"b := 'Grüße \xff'"
		r"c := '\xc3\xa9 \xc3'": r"c := '\xc3\xa9 \xc3'"
		r"d := c'\x1b[0m'": r"d := c'\x1b[0m'"
		r"e := '\x41B${n}\x43\e'": r"e := '\x41B${n}\x43\e'"
	})
}

fn test_string_quote_is_normalized_to_single() {
	expect_formatted(#{
		'x := "double"': "x := 'double'"
		r'y := "\xda\x46"': r"y := '\xda\x46'"
		'w := "it\'s"': 'w := "it\'s"'
		r"v := 'a\x27b\'c'": r"v := 'a\x27b\'c'"
	})
}

fn test_wfmt_off_on() {
	expect_formatted(#{
		'x:=1\n// w:fmt off\ny  :=  2\nz:=3\n// w:fmt on\nw:=4': 'x := 1\n// w:fmt off\ny  :=  2\nz:=3\n// w:fmt on\nw := 4'
		'a:=1\n// w:fmt off\nb  :=  2': 'a := 1\n// w:fmt off\nb  :=  2'
		'// w:fmt off\nx:=1\ny  :=  2': '// w:fmt off\nx:=1\ny  :=  2'
	})
}

fn test_if_cond_wrapping() {
	expect_formatted(#{
		'if a||b {\nx:=1\n}': 'if a || b {\n\tx := 1\n}'
	})
	expect_formatted(#{
		'if aa || bb || cc || dd || ee || ff || gg || hh || ii || jj || kk || ll || mm || nn || oo || pp || qq || rr || ss || tt {\nx:=1\n}': 'if aa || bb || cc || dd || ee || ff || gg || hh || ii || jj || kk || ll || mm || nn || oo || pp || qq || rr || ss\n\t|| tt {\n\tx := 1\n}'
	})

	// `&&` binds tighter than `||`
	expect_formatted(#{
		'if aa && bb && cc && dd && ee && ff && gg && hh && ii && jj && kk && ll && mm && nn && oo && pp && qq && rr && ss && tt {\nx:=1\n}': 'if aa && bb && cc && dd && ee && ff && gg && hh && ii && jj && kk && ll && mm && nn && oo && pp && qq && rr && ss\n\t&& tt {\n\tx := 1\n}'
	})
	expect_formatted(#{
		'if nn == 1 || nn == 2 || nn == 3 || nn == 4 || nn == 5 || nn == 6 || nn == 7 || nn == 8 || nn == 9 || nn == 10 || nn == 11 {\nx:=1\n}': 'if nn == 1 || nn == 2 || nn == 3 || nn == 4 || nn == 5 || nn == 6 || nn == 7 || nn == 8 || nn == 9 || nn == 10\n\t|| nn == 11 {\n\tx := 1\n}'
	})
}

fn test_comptime_to() {
	expect_formatted(#{
		r'x:=$to.<int>(p)': r'x := $to.<int>(p)'
		r'x:=$to.<Pt>( p )': r'x := $to.<Pt>(p)'
		r'x:=$to.<&int>(p)': r'x := $to.<&int>(p)'
		r'x:=$to.<string>(a.data)': r'x := $to.<string>(a.data)'
	})
}

fn test_map_literals() {
	expect_formatted(#{
		'#{1:10,2:20}': '#{1: 10, 2: 20}'
		'#{1:10,2:20,}': '#{1: 10, 2: 20}'
		'#{"a":1,"b":2}': "#{'a': 1, 'b': 2}"
		'#[int]int{}': '#[int]int{}'
		'#[string]int{}': '#[string]int{}'
		'#[int]int{@allocator:a.alloc()}': '#[int]int{@allocator: a.alloc()}'
	})
}

fn test_array_literals() {
	expect_formatted(#{
		'[1,2,3]': '[1, 2, 3]'
		'[1,2,3,]': '[1, 2, 3]'
		'[1.0,2.0,3.0]': '[1.0, 2.0, 3.0]'
		'[1.0,2.0,3.0,]': '[1.0, 2.0, 3.0]'
		'[1.2,2.1,3.3,]': '[1.2, 2.1, 3.3]'
		'["42","ddd",\'yo\']': "['42', 'ddd', 'yo']"
		'[true,false, true,   \t   false]': '[true, false, true, false]'
		'[1 + 2, 2 + 3, 3 + 3,]': '[1 + 2, 2 + 3, 3 + 3]'
	})
}

fn test_fixed_array_redundant_casts_removed() {
	expect_formatted(#{
		'count :: 4\nx :: [count]u8{u8(255), u8(80), u8(255), u8(110)}': 'count :: 4\nx :: [count]u8{255, 80, 255, 110}'
		'x := [2]f32{f32(1.5),f32(2.5)}': 'x := [2]f32{1.5, 2.5}'
		'x := [2]f64{f64(1),f64(2)}': 'x := [2]f64{1, 2}'
		'x := [2]i8{i8(-1),i8(2)}': 'x := [2]i8{-1, 2}'
		'x := [2]u8{u8(0x1f),u8(0b101)}': 'x := [2]u8{0x1f, 0b101}'
		'x := [2]usize{usize(1),usize(2)}': 'x := [2]usize{1, 2}'
		'x := [2]u8{init: u8(9)}': 'x := [2]u8{init: 9}'
		'x := []u8{len: 2, init: u8(7)}': 'x := []u8{len: 2, init: 7}'
		'x := [2][2]u8{[2]u8{u8(1),u8(2)}, [2]u8{u8(3),u8(4)}}': 'x := [2][2]u8{[2]u8{1, 2}, [2]u8{3, 4}}'
		// out of range literals
		'x := [2]u8{u8(300), 2}': 'x := [2]u8{300, 2}'
		'x := [2]u8{u8(-1), 2}': 'x := [2]u8{-1, 2}'
		'x := [2]i8{i8(-129), 2}': 'x := [2]i8{-129, 2}'
	})
}

fn test_typed_decl_redundant_casts_removed() {
	expect_formatted(#{
		'count :u8: u8(200)': 'count :u8: 200'
		'ratio :f32: f32(1.5)': 'ratio :f32: 1.5'
		'count :u8: u8(300)': 'count :u8: 300'
		// not the declared type or not a literal
		'count :u8: u32(200)': 'count :u8: u32(200)'
		'count :u8: u8(other)': 'count :u8: u8(other)'
		'count :u8: u8(1) + 2': 'count :u8: u8(1) + 2'
		'count := u8(200)': 'count := u8(200)'
		'count :&u8: &u8(200)': 'count :&u8: &u8(200)'
	})
}

fn test_map_literal_keeps_only_the_first_pairs_casts() {
	expect_formatted(#{
		// `#{k: v, ...}` first pair dictates type(s)
		"m := #{'a': u8(1), 'b': u8(2), 'c': u8(3)}": "m := #{'a': u8(1), 'b': 2, 'c': 3}"
		'm := #{u8(1): 5, u8(2): 6}': 'm := #{u8(1): 5, 2: 6}'
		"m := #{'a': f32(1.5), 'b': f32(2.5)}": "m := #{'a': f32(1.5), 'b': 2.5}"
		"m := #{'a': u8(1)}": "m := #{'a': u8(1)}"
		"m := #{'a': u8(1), 'b': u8(y)}": "m := #{'a': u8(1), 'b': u8(y)}"
		"m := #{'a': u8(1), 'b': u32(2)}": "m := #{'a': u8(1), 'b': u32(2)}"
		"m := #{'a': 1, 'b': u8(2)}": "m := #{'a': 1, 'b': u8(2)}"
	})
}

fn test_untyped_array_keeps_only_the_first_cast() {
	expect_formatted(#{
		'x := [u8(1),u8(2),u8(3)]': 'x := [u8(1), 2, 3]'
		'x := [f32(1.5),f32(2.5)]': 'x := [f32(1.5), 2.5]'
		'x := [i8(-1),i8(-2)]': 'x := [i8(-1), -2]'
		'x := [u8(1)]': 'x := [u8(1)]'
		'x := [u8(1),u8(y),u8(3)]': 'x := [u8(1), u8(y), 3]'
		'x := [u8(1),u8(2) + u8(3)]': 'x := [u8(1), u8(2) + u8(3)]'
		'x := [u8(1),u8(300)]': 'x := [u8(1), 300]'
		'x := [&u8(1),&u8(2)]': 'x := [&u8(1), &u8(2)]'
		'x := [1,u8(2)]': 'x := [1, u8(2)]'
		'x := [f32(1),f64(2)]': 'x := [f32(1), f64(2)]'
	})
}

fn test_casts_that_are_not_redundant_are_kept() {
	expect_formatted(#{
		'y := 5\nx := [2]u8{u8(y), 2}': 'y := 5\nx := [2]u8{u8(y), 2}'
		'x := [2]u8{u8(1) + u8(2), 3}': 'x := [2]u8{u8(1) + u8(2), 3}'
		'x := [2]u8{u8(id(1)), 2}': 'x := [2]u8{u8(id(1)), 2}'
		'x := [2]f64{f32(1.5), 2.0}': 'x := [2]f64{f32(1.5), 2.0}'
		'x := [2]u32{u8(1), 2}': 'x := [2]u32{u8(1), 2}'
		'x := [2]u32{u32(`a`), 2}': 'x := [2]u32{u32(`a`), 2}'
		'x := [2]bool{bool(true), false}': 'x := [2]bool{bool(true), false}'
		'x := [2]u8{u8(1.5), 2}': 'x := [2]u8{u8(1.5), 2}'
	})
}

fn test_assert_message() {
	expect_formatted(#{
		"assert x==1,   'x must be 1'": "assert x == 1, 'x must be 1'"
		'assert x==1': 'assert x == 1'
	})
}

fn test_poly_value_arg_is_echoed_as_written() {
	expect_formatted(#{
		'x := ValueBuf.<size, int>{}': 'x := ValueBuf.<size, int>{}'
		'y := ValueBuf.<4, int>{}': 'y := ValueBuf.<4, int>{}'
		'z := ValueBuf.<size * 2, int>{}': 'z := ValueBuf.<size * 2, int>{}'
	})
}

fn test_match_branch_comments() {
	expect_formatted(#{
		'fn f(x int) int {\n\treturn match x {\n\t\t1 { 2 } // one\n\t\t// own line\n\t\t3 { 4 }\n\t\telse { 0 } // else\n\t}\n}': 'fn f(x int) int {\n\treturn match x {\n\t\t1 { 2 } // one\n\t\t// own line\n\t\t3 { 4 }\n\t\telse { 0 } // else\n\t}\n}'
		'fn f(x int) int {\n\treturn match x { 1 { 2 } else { 0 } } // after\n}': 'fn f(x int) int {\n\treturn match x {\n\t\t1 { 2 }\n\t\telse { 0 }\n\t} // after\n}'
	})
}

fn test_for_empty_post_stmt() {
	expect_formatted(#{
		'for i := 0; i < 3;   {\n\ti += 1\n}': 'for i := 0; i < 3; {\n\ti += 1\n}'
	})
}
