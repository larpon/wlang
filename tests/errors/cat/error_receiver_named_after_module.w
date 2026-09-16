$import strconv

struct Counter {
	n int
}

fn (strconv &Counter) bump() int {
	return strconv.n + 1
}

fn main() {
	println(strconv.f64_str(1.5, context.@allocator))
	c :: Counter{
		n: 1
	}
	println(c.bump())
}
