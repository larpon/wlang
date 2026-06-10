// Run with `-d trace_allocators` (see `cmd_w_defines_test.v`).
// TODO: make W wtest: like directive like V has someday??
$import mem

fn pool_proc(ud &void, mode mem.AllocatorMode, size u64, ptr &void) &void {
  if mode == mem.AllocatorMode.alloc {
    return mem.c_malloc(usize(size))
  }
  if mode == mem.AllocatorMode.resize {
    return mem.c_realloc(ptr, usize(size))
  }
  mem.c_free(ptr)
  return nil
}

fn main() {
  // 'default'
  d :: mem.default_allocator()
  p :: d.alloc(8)
  d.free(p)

  // 'pool'
  pool :: mem.Allocator{
    tag:       "pool"
    on_alloc:  pool_proc
    user_data: nil
  }

  arr := []int{len: 3, allocator: pool}
  arr[0] = 1

  push_context {
    context.allocator = pool
    s :: "hello world".substr(0, 5)
  }
}
