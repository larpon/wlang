libm :: $system_library 'libm'

$load './math_f32.w'
$load './pi.w'

fn abs(num f64) f64 {
	if num < 0 {
		return -num
	} else {
		return num
	}
}


// pow returns `x`, raised to the power of `y`.
fn pow(x f64, y f64) f64 $foreign libm
