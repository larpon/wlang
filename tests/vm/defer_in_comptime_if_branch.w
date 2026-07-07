fn pick() int {
	$if @os.windows {
		defer {
			println('win cleanup')
		}
		return 1
	} $else {
		defer {
			println('other cleanup')
		}
		return 2
	}
}

println(pick().str())
