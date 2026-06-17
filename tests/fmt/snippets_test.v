import w.asserts

fn test_comments() {
	asserts.expect_formatted({
		'x := 5 // hi\ny := 6':                 'x := 5 // hi\ny := 6'
		'x := 1\n// alone\ny := 2':             'x := 1\n// alone\ny := 2'
		'// doc\nx := 1':                       '// doc\nx := 1'
		'fn f() {\na := 1 // inner\n// end\n}': 'f :: fn f() {\n  a := 1 // inner\n  // end\n}'
		'struct P {\nx int // ex\ny int\n}':    'struct P {\nx int // ex\ny int\n}'
		'struct P {\nx int /* b */\n}':         'struct P {\nx int /* b */\n}'
	})!
}

fn test_wfmt_off_on() {
	asserts.expect_formatted({
		'x:=1\n// w:fmt off\ny  :=  2\nz:=3\n// w:fmt on\nw:=4': 'x := 1\n// w:fmt off\ny  :=  2\nz:=3\n// w:fmt on\nw := 4'
		'a:=1\n// w:fmt off\nb  :=  2':                          'a := 1\n// w:fmt off\nb  :=  2'
		'// w:fmt off\nx:=1\ny  :=  2':                          '// w:fmt off\nx:=1\ny  :=  2'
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

fn test_foreign_decl() {
	asserts.expect_formatted({
		'libm :: \$system_library "libm"\nfn pow(x f64, y f64) f64 \$foreign libm':           "libm :: \$system_library 'libm'\npow :: fn pow(x f64, y f64) f64 \$foreign libm"
		'libm :: \$system_library "libm"\nfn power(x f64, y f64) f64 \$foreign libm \'pow\'': "libm :: \$system_library 'libm'\npower :: fn power(x f64, y f64) f64 \$foreign libm 'pow'"
	})!
}

fn test_attributes_struct_decl() {
	asserts.expect_formatted({
		'@[params]\nstruct A { x int }':            '@[params]\nstruct A {\nx int\n}'
		'@[a]\n@[b: 5]\nstruct B { y int }':        '@[a; b: 5]\nstruct B {\ny int\n}'
		"@[a; b: 'x'; c]\nstruct C { z int }":      "@[a; b: 'x'; c]\nstruct C {\nz int\n}"
		'@[unused]\nunion U2 { i int\n s string }': '@[unused]\nunion U2 {\ni int\ns string\n}'
	})!
}
