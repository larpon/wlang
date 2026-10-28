// w:fmt off
x :: $if @os.linux { 100 } $else { fn() int { return 1 } }

fn main() {
  println(1)
}
