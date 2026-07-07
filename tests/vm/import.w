$import './test_modules/testmod' as testmod

assert testmod.return_pi() == 3.14159265358979323846264338327950288419716939937510582097494459
println(testmod.return_pi())
