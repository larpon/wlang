$import '../test_modules/testimportenummod' as em

fn main() {
	s :: em.make_summer()
	w :: em.make_winter()
	s2 :: em.make_summer()
	assert !em.seasons_equal(s, w)
	assert em.seasons_equal(s, s2)
	assert em.is_summer(s)
	assert !em.is_summer(w)
}
