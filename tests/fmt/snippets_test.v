import w.asserts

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
