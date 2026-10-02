// w:fmt off
$import time

struct Box {
  ch chan int
  chs []chan f64
}

fn worker(ch chan int, out chan i64) ! {
	for {
		x := <-ch or { break }
		out <- i64(x)!
	}
	v :=   <-ch!
	ch <- v or { return }
}

fn main() {
	ch := chan int{cap:   10}
	unbuf := chan f64{  }
	ch   <-   4
	x := <-ch
	outer: for i in 0..3 {
		for j in 0..3 {
			if j == 1 { continue outer }
			if i == 2 { break   outer }
		}
	}
	select {
		a := <-ch {
			println(a)
		}
		unbuf <- 1.5 {}
		x = <-ch {
		}
		10 * time.millisecond {
			println('timeout')
		}
	}
	ok := select {
		_ := <-ch {}
		else {}
	}
	ch.close()
	for select {
		y := <-ch {
			println(y)
		}
	} {}
	println(ch.len)
	println(ch.cap)
	println(ch.closed)
}
