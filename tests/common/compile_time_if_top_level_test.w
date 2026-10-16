mode :: $if @d.mode { @d.mode } $else { 0 }

// top-level `$if` *statements* are only allowed if the last statement is a `$load` or `$import`
$if mode > 0 {
	$load '../parser/loaded.w'
}

$if @os.linux || mode == 1 || mode == 2 {
	mode_plus :: mode + 1
	$if mode_plus == 3 {
		$import os
	} $else {
		$import mem
	}
} $else $if mode == 4 {
	$import math
}

// avoid unused module errors
fn __touch_import() {
	$if @os.linux || mode == 1 || mode == 2 {
		$if mode + 1 == 3 {
			os.fflush(nil)
		} $else {
			mem.free(nil)
		}
	} $else $if mode == 4 {
		println(math.pi.str())
	}
}

// All other top-level `$if` constructs must be *expressions*, and they *must* always have an `$else` branch
level :: $if mode > 6 {
	mode_plus := mode + 1
	mode_plus++
	mode_plus // level >= 9
} $else {
	0
}

func :: $if mode == 8 {
	mode_plus := mode + 1
	mode_plus++ // 10
	$if mode_plus == 10 {
		fn(n int) int {
			return n + 10
		}
	} $else {
		fn(n int) int {
			return n - 1
		}
	}
} $else {
	fn(n int) int {
		return n - 2
	}
}

fn test_compile_time_if_top_level() {
	res :: func(20)
	println(res)
	// TODO: make asserts for different values of `@d.mode`/`mode` ...
}
