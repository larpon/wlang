assert true == true
assert (!true) == false
assert false == false
assert (true == false) == false
assert (false == false) == true
assert (true != false) == true
assert (1 > 2) == false
assert (11 < 12) == true
assert (3 >= 2) == true
assert (4 <= 3) == false
assert (14 != 30) == true
assert (140 == 300) == false
assert (42 == 42) == true
assert (1 < 2) == true
assert (1 < 1) == false
assert (1 > 1) == false
assert (1 == 1) == true
assert (1 != 1) == false
assert (1 == 2) == false
assert (1 != 2) == true
assert (true == true) == true
assert (false != true) == true
assert ((1 < 2) == true) == true
assert ((1 < 2) == false) == false
assert ((1 > 2) == true) == false
assert ((1 > 2) == false) == true
assert (!false) == true
assert (!!true) == true
assert (!!false) == false
assert ((10 + 50 + -5 - 5 * 2 / 2) < (100 - 35)) == true
assert (true && true) == true
assert (true || true) == true
// assert (!(if false { 5 })) == true // TODO: the inner if expr correctly leaves a Nil on the stack, force an `else` in such cases?
// assert (!!5) == true // TODO: should be a type mismatch error, currently Value = 0
// assert (-(1 > 2) == true) == false // TODO: should be a type mismatch error, currently Value = 0
// assert (!5) == false // TODO: should be a type mismatch error, currently Value = 0
