$import mem

fn tracker_proc(user_data &void, mode mem.AllocatorMode, size u64, ptr &void) &void {
  cnt :: &u8(user_data)
  if cnt != nil {
    cnt[0] = cnt[0] + 1
  }
  if mode == mem.AllocatorMode.alloc {
    return mem.c_malloc(usize(size))
  }
  if mode == mem.AllocatorMode.resize {
    return mem.c_realloc(ptr, usize(size))
  }
  mem.c_free(ptr)
  return nil
}

fn make_tracked_arr(counter &void) []int {
  push_context {
    context.allocator = mem.make_allocator(tracker_proc, counter)
    arr := []int{}
    arr << 1
    arr << 2
    return arr
  }
  return []int{}
}

fn main() {
  counter := mem.c_malloc(1)
  counter[0] = 0

  arr := make_tracked_arr(counter)
  inside :: counter[0]
  // tracker must have been invoked at least once during creation
  assert inside >= 1

  // Default `context.allocator` is active now
  arr << 3
  arr << 4
  arr << 5
  arr << 6
  arr << 7
  arr << 8
  arr << 9
  arr << 10
  arr << 11
  arr << 12

  outside :: counter[0]
  assert outside > inside

  mem.c_free(counter)
}
