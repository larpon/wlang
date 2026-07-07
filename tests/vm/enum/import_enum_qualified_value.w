$import '../test_modules/testimportenummod' as em

s :: em.Season.summer
assert em.is_summer(s)
