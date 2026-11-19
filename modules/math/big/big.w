// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

pub zero_int :: Integer{
	digits:   []u64{len: 0}
	signum:   0
	is_const: true
}
pub one_int :: Integer{
	digits:   [u64(1)]
	signum:   1
	is_const: true
}
pub two_int :: Integer{
	digits:   [u64(2)]
	signum:   1
	is_const: true
}
pub three_int :: Integer{
	digits:   [u64(3)]
	signum:   1
	is_const: true
}

$load './integer.w'
$load './array_ops.w'
$load './division_array_ops.w'
$load './exponentiation.w'
$load './special_array_ops.w'
$load './min_max.w'
$load './prime.w'
