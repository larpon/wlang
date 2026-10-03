struct Line {
	current []rune
	history [][]rune
}

fn (l &Line) edit() {
	l.current.insert(0, rune(120))
	l.current.insert(1, `y`)
	l.history.insert(0, l.current)
}

fn test_array_insert_member_receiver() {
	l := Line{}
	l.edit()
	assert l.current.len == 2
	assert l.history.len == 1
	println('${l.current[0]}${l.current[1]} ${l.history[0].len}')
}
