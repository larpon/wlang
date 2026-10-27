libm :: $system_library 'libm' // TODO: could also be: `libm :: 'libm' @[system_library]` e.g. a tag??
$c libm {
	#include <math.h>
	$flag .ld -lm
}

// TODO: could also be: `@[foreign libm] fn pow(x f64, y f64) f64` e.g. a tag??

// pow returns `x`, raised to the power of `y`.
fn pow(x f64, y f64) f64 $foreign libm

// powf returns `x`, raised to the power of `y`.
fn powf(x f32, y f32) f32 $foreign libm

assert pow(2, 3) == 8.0
assert powf(2, 3) == f32(8.0)
