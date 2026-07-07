$import './test_modules/m' as m
$import math as t

assert m.answer() == 42
assert t.pi > 3.14
println(m.answer().str())
