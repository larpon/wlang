$import '../cycle_b' as cycle_b

fn ping() {
	cycle_b.pong()
}
