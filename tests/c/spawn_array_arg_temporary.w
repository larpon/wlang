$import time

fn first(a []int) int {
	time.sleep(20 * time.millisecond)
	return a[0]
}

fn main() {
	nums := [0, 1, 2, 3]
	threads := []thread int{}
	for i := 0; i < nums.len; i++ {
		threads << spawn first(nums.slice_view(i, i + 1))
	}
	firsts := threads.wait()
	assert firsts == [0, 1, 2, 3]
	println(firsts)
}
