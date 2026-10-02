$import rand

struct Histo {
	lo f64
	ct int
}

// The sample size to be used; keep cpu time less than 5 seconds
count :: 9100100
// Two sets of seeds
seeds :: [[u32(2742798260), 2159764996], [u32(2135051596), 958016781]]

fn test_f32() {
	histo := []Histo{}
	candidate := f32(0.0)

	histo << Histo{
		lo: 1.0e-9
		ct: 0
	}
	histo << Histo{
		lo: 1.0e-6
		ct: 0
	}
	histo << Histo{
		lo: 1.0e-4
		ct: 0
	}
	histo << Histo{
		lo: 1.0e-2
		ct: 0
	}
	histo << Histo{
		lo: 1.0e00
		ct: 0
	}

	for seed in seeds {
		rand.seed(seed)
		for _ in 0..count {
			candidate = rand.f32()
			for i in 0..histo.len {
				if candidate < histo[i].lo {
					histo[i].ct += 1
				}
			}
		}
	}
	println(' f32  ')
	println(histo)
	assert histo[0].ct == 4
	assert histo[1].ct == 21
	assert histo[2].ct == 1821
	assert histo[3].ct == 182583
	assert histo[4].ct == 18200200
	for i in 0..histo.len {
		histo[i].ct = 0
	}
	for seed in seeds {
		rand.seed(seed)
		for _ in 0..count {
			candidate = rand.f32cp()
			for i in 0..histo.len {
				if candidate < histo[i].lo {
					histo[i].ct += 1
				}
			}
		}
	}
	println(' f32cp')
	println(histo)
	assert histo[0].ct == 0
	assert histo[1].ct == 22
	assert histo[2].ct == 1829
	assert histo[3].ct == 142203
	assert histo[4].ct == 18200200
}

fn test_f64() {
	histo := []Histo{}
	candidate := f64(0.0)

	histo << Histo{
		lo: 1.0e-9
		ct: 0
	}
	histo << Histo{
		lo: 1.0e-6
		ct: 0
	}
	histo << Histo{
		lo: 1.0e-4
		ct: 0
	}
	histo << Histo{
		lo: 1.0e-2
		ct: 0
	}
	histo << Histo{
		lo: 1.0e00
		ct: 0
	}

	for seed in seeds {
		rand.seed(seed)
		for _ in 0..count {
			candidate = rand.f64()
			for i in 0..histo.len {
				if candidate < histo[i].lo {
					histo[i].ct += 1
				}
			}
		}
	}
	println(' f64  ')
	println(histo)
	assert histo[0].ct == 0
	assert histo[1].ct == 25
	assert histo[2].ct == 1763
	assert histo[3].ct == 182552
	assert histo[4].ct == 18200200
	for i in 0..histo.len {
		histo[i].ct = 0
	}
	for seed in seeds {
		rand.seed(seed)
		for _ in 0..count {
			candidate = rand.f64cp()
			for i in 0..histo.len {
				if candidate < histo[i].lo {
					histo[i].ct += 1
				}
			}
		}
	}
	println(' f64cp')
	println(histo)
	assert histo[0].ct == 0
	assert histo[1].ct == 22
	assert histo[2].ct == 1787
	assert histo[3].ct == 182160
	assert histo[4].ct == 18200200
}

// NOTE: W has no test runner for `.w` files yet, `main` calls the tests in order
fn main() {
	test_f32()
	test_f64()
}
