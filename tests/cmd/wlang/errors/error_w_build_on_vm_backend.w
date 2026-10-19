$import w.build

fn main() {
	println(build.w(name: 'w_on_vm') or { panic(err.msg()) })
}
