$import math
$import rand

// The sample size to be used
count :: 2000
// Accepted error is within 5% of the actual values.
error_ :: 0.05
// The seeds used (for reproducible testing)
seeds :: [[u32(0x24ffff), 0xabcd], [u32(0x141024), 0x42851], [u32(0x1452), 0x90cd]]

fn test_bernoulli() {
	ps := [0.0, 0.1, 1.0 / 3.0, 0.5, 0.8, 17.0 / 18.0, 1.0]

	for seed in seeds {
		rand.seed(seed)
		for p in ps {
			successes := 0
			for _ in 0..count {
				if rand.bernoulli(p) or { false } {
					successes++
				}
			}
			assert math.abs(f64(successes) / count - p) < error_
		}
	}
}

fn test_binomial() {
	ns := [100, 200, 1000]
	ps := [0.0, 0.5, 0.95, 1.0]

	for seed in seeds {
		rand.seed(seed)
		for n in ns {
			for p in ps {
				np := f64(n) * p
				npq := np * (1 - p)

				sum := 0
				var := 0.0
				for _ in 0..count {
					x := rand.binomial(n, p) or { 0 }
					sum += x
					dist := (f64(x) - np)
					var += dist * dist
				}

				assert math.abs(f64(sum / count) - np) / n < error_
				assert math.abs(f64(var / count) - npq) / n < error_
			}
		}
	}
}

fn test_normal_pair() {
	mus := [0, 10, 100, -40]
	sigmas := [1, 2, 40, 5]
	total := 2 * count

	for seed in seeds {
		rand.seed(seed)
		for mu in mus {
			for sigma in sigmas {
				sum := 0.0
				var := 0.0
				for _ in 0..count {
					pair := rand.normal_pair(mu: mu, sigma: sigma) or { rand.NormalPairRetRes{} }
					x := pair.x
					y := pair.y
					sum += x + y
					dist_x := x - mu
					dist_y := y - mu
					var += dist_x * dist_x
					var += dist_y * dist_y
				}

				variance := sigma * sigma
				assert math.abs(f64(sum / total) - mu) / sigma < 1
				assert math.abs(f64(var / total) - variance) / variance < 2 * error_
			}
		}
	}
}

fn test_normal() {
	mus := [0, 10, 100, -40, 20]
	sigmas := [1, 2, 5]

	for seed in seeds {
		rand.seed(seed)
		for mu in mus {
			for sigma in sigmas {
				sum := 0.0
				var := 0.0
				for _ in 0..count {
					x := rand.normal(mu: mu, sigma: sigma) or { 0.0 }
					sum += x
					dist := x - mu
					var += dist * dist
				}

				variance := sigma * sigma
				assert math.abs(f64(sum / count) - mu) / sigma < 1
				assert math.abs(f64(var / count) - variance) / variance < 2 * error_
			}
		}
	}
}

fn test_exponential() {
	lambdas := [1.0, 10, 1 / 20.0, 1 / 10000.0, 1 / 524.0, 200]

	for seed in seeds {
		rand.seed(seed)
		for lambda in lambdas {
			mu := 1 / lambda
			variance := mu * mu
			sum := 0.0
			var := 0.0
			for _ in 0..count {
				x := rand.exponential(lambda)
				sum += x
				dist := x - mu
				var += dist * dist
			}

			assert math.abs((f64(sum / count) - mu) / mu) < error_
			assert math.abs((f64(var / count) - variance) / variance) < 2 * error_
		}
	}
}

// NOTE: W has no test runner for `.w` files yet, `main` calls the tests in order
fn main() {
	test_bernoulli()
	test_binomial()
	test_normal_pair()
	test_normal()
	test_exponential()
}
