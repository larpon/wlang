// NOTE: C backend only
//
// Test closures made in threads at ~the same time
c_workers :: 4
c_closures :: 5000

fn adder(n int) fn (int) int {
	return fn [n](x int) int {
		return x + n
	}
}

fn make_and_sum(id int) int {
	fs := []fn (int) int{}
	for i in 0..c_closures {
		fs << adder(id * c_closures + i)
	}
	sum := 0
	for i, f in fs {
		assert f(1) == id * c_closures + i + 1
		sum += f(0) - id * c_closures
	}
	fs.free()
	return sum
}

fn main() {
	ts := []thread int{}
	for id in 0..c_workers {
		ts << spawn make_and_sum(id)
	}
	sums :: ts.wait()
	assert sums.len == c_workers
	for sum in sums {
		assert sum == c_closures * (c_closures - 1) / 2
	}
}
