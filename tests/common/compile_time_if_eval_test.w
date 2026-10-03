mode :: $if @d.if_mode {
	@d.if_mode
} $else {
	'off'
}

fn test_compile_time_if_eval() {
	$if 'a' == 'a' {
		println('string eq')
	}
	$if 'a' != 'b' {
		println('string ne')
	}
	$if 1 == 1 && 2 > 1 {
		println('int cmp')
	}
	$if 1.5 >= 1.0 || false {
		println('float cmp')
	}
	$if !false {
		println('not')
	}
	$if ('a' == 'b') || (2 > 1 && !false) {
		println('grouped')
	}
	$if 3 <= 2 {
		println('never')
	} $else $if 'x' == 'y' {
		println('never either')
	} $else {
		println('else chain')
	}
	$if @d.if_mode {
		$if @d.if_mode == 'on' {
			println('picked: on')
		} $else {
			println('picked: other')
		}
	} $else {
		println('picked: off')
	}
	println('mode: ${mode}')
}
