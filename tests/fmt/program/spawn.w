// w:fmt off
struct Worker {
  id int
}

fn (w &Worker) run(n int) int {
return w.id + n
}

fn work(a int, b int) int {
	return a + b
}

fn noop() {}

fn main() {
	t := spawn work(1,   2)
	assert t.wait( ) == 3

	wk := Worker{id: 7}
	t2 :thread int: spawn wk.run( 3 )
	assert t2.wait() == 10

	fns := [work]
	t3 := spawn fns[0](4, 5)
	assert t3.wait() == 9

	t4 :thread: spawn noop( )
	t4.wait()
	spawn noop()
}
