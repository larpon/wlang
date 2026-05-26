enum AllocatorMode {
  alloc
  free
  resize
}

fn default_allocator_proc(user_data &void, mode AllocatorMode, size u64, ptr &void) &void {
  return match mode {
    .alloc {
      nil
    }
    .resize {
      nil
    }
    .free {
      nil
    }
  }
}

fn main() {
  default_allocator_proc(nil, .free, 0, nil)
}
