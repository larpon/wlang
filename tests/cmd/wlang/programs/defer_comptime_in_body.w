fn work() {
	defer {
		$if @os.linux {
			println('cleanup')
		} $else $if @os.macos {
			println('cleanup')
		} $else {
			println('cleanup')
		}
	}
	println('work')
}

fn main() {
	work()
}
