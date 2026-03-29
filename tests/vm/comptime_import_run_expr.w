$import math

a :: $run math.abs(-3.14)
b :: $run math.pow(2.0, 10.0)
println(a)
println(b)
assert a == 3.14
assert b == 1024.0
