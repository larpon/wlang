$import '../test_modules/testimportstructmod' as sm

p :: sm.make_point(3, 4)
assert p.sum() == 7
p2 :: sm.make_point(10, 20)
assert p2.sum() == 30
