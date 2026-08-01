$if @os.windows {
	dead :: [2]u8{1, 2, 3} // TODO: needs fixing on Windows ...
} $else {
	live :: [3]u8{1, 2, 3}
}

fn main() {
	$if !@os.windows {
		assert live[2] == u8(3)
	}
}
