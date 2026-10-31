fn main() {
	$if @d.auto_quit {
		println(f32(@d.auto_quit) * 1000.0)
	} $else {
		println('not taken')
	}
}
