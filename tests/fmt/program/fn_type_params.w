// w:fmt off
fn apply(f fn (int), g fn (chan int) int, h fn (chan int, thread int) !int, i fn () &void) {
}

fn main() {
  j :fn (int): fn (x int) {
  }
  k :fn (fn (chan int)) chan int: fn (f fn (chan int)) chan int {
    return chan int{}
  }
}
