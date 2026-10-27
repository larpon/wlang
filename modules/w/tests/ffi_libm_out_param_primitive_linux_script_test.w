$test {
	os: linux
}

libm :: $system_library 'libm'
$c libm {
	#include <math.h>
	$flag .ld -lm
}

fn frexp(value f64, exp &int) f64 $foreign libm
fn modff(value f32, iptr &f32) f32 $foreign libm

fn frexp_exp() int {
	e := 0
	frexp(8.0, &e)
	return e
}

assert frexp_exp() == 4

fn modff_int_part() f32 {
	ip :f32: 0.0
	modff(3.75, &ip)
	return ip
}

ip := modff_int_part()
assert ip > 2.99 && ip < 3.01
