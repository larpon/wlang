$import strconv as sc
$import mem

pub struct Counter {
	n int
}

// NOTE: receiver is `strconv` just like the imported, but aliased as `sc`, module.
// We also test that the program `$import`ing this module does not cause a module shadowing error
// since it also `$import strconv` ...
pub fn (strconv &Counter) bump() int {
	return strconv.n + 1
}

pub fn (strconv &Counter) as_str(a mem.Allocator) string {
	return sc.f64_str(f64(strconv.n), a)
}

pub fn new_counter(n int) Counter {
	return Counter{
		n: n
	}
}
