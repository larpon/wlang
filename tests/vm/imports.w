$import './test_modules/testmod' as testmod
$import math

assert testmod.return_pi() == math.pi
println(testmod.return_pi())
println(math.pi)
