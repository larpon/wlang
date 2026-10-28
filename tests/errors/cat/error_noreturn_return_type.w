@[noreturn]
fn stop(msg string) int {
	panic(msg)
}

fn main() {
	stop('done')
}
