$import '../test_modules/testimportenummod' as em

s :: em.make_summer()
assert em.seasons_equal(s, em.make_summer())
