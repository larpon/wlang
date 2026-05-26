$import mem

fn main() {
  m :: mem.AllocatorMode.alloc
  if m == mem.AllocatorMode.alloc {
    println('alloc')
  }
}
