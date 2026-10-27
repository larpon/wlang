libm :: $system_library 'libm'
$c libm {
	#include <math.h>
	$flag .ld -lm
}

// Test symbol renaming:
// * `power` is the W identifier
// * `pow` is the C symbol in libm
fn power(x f64, y f64) f64 $foreign libm 'pow'

assert power(2, 3) == 8.0
assert power(5, 2) == 25.0
