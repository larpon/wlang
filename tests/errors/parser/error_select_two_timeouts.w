// w:fmt off
fn main() {
	ch := chan int{cap: 1}
	select {
		x := <-ch {
			println(x)
		}
		10 {}
		20 {}
	}
}
