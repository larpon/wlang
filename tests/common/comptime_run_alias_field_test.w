alias Moons = int

struct Bx {
	moons Moons
}

fn make() int {
	b :: Bx{
		moons: 3
	}
	return b.moons
}

ran :: $run make()

fn test_comptime_run_alias_field() {
	assert ran == 3
}
