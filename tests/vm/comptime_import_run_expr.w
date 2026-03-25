$import math

a :: $run math.abs(-3.14)
// TODO: b :: $run math.pow(2.0, 10.0) // can not run function from same module twice??
println(a)
assert a == 3.14
// TODO: assert b == 1024.0
