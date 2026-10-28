@[noreturn]
fn stop(msg string) {
	if msg == '' {
		return
	}
	panic(msg)
}

fn main() {
	stop('done')
}
