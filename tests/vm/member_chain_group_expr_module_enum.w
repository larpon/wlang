$import mem

fn main() {
  assert (mem).AllocatorMode.alloc == .alloc
  assert (mem).AllocatorMode.free == .free
  assert (mem).AllocatorMode.resize == .resize
}
