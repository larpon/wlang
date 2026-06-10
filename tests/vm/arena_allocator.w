$import mem

fn main() {
  arena := mem.make_arena(1024)
  a :: arena.allocator()

  raw1 :: a.alloc(4)
  raw2 :: a.alloc(4)
  assert raw1 != nil
  assert raw2 != nil

  p1 :: &u8(raw1)
  p2 :: &u8(raw2)
  p1[0] = 42
  p2[0] = 99
  assert p1[0] == 42
  assert p2[0] == 99
  assert arena.offset == 32

  a.free(raw2)
  assert arena.offset == 32

  grown :: a.resize(raw2, 40)
  assert grown == raw2
  assert arena.offset == 64

  arena.reset()
  assert arena.offset == 0

  big :: a.alloc(2048)
  assert big == nil
  assert arena.offset == 0

  push_context {
    context.allocator = a
    arr := []int{}
    arr << 1
    arr << 2
    arr << 3
    assert arr[0] == 1
    assert arr[2] == 3
    assert arena.offset > 0
  }

  arena.free()
  assert arena.base == nil
}
