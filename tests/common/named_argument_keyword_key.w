@[params]
struct Opts {
	ptr   bool = true
	alias bool
}

fn f(opts Opts) bool {
	return opts.alias
}

fn main() {
	assert f(ptr: false, alias: true)
	println(f(ptr: false, alias: true).str())
}
