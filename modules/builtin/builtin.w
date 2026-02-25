//test :: 0
libc :: $system_library 'libc'

fn malloc(size usize) &void $foreign libc

// TODO: fn realloc(a &void, b usize) &void $foreign libc

fn free(ptr &void) $foreign libc

fn sleep(seconds u32) u32 $foreign libc
