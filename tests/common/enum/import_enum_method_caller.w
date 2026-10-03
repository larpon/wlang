$import '../test_modules/testimportenummod' as em

s :: em.make_summer()
assert s.is_warm()
w :: em.make_winter()
assert !w.is_warm()
