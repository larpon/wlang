$test {
	os: linux
}

$import mem

fn test_map_protect_and_unmap_pages() {
	size := usize(8192)
	pages := &u8(mem.map_pages(size, mem.c_map_read | mem.c_map_write, mem.c_map_private | mem.c_map_anonymous, -1, i64(0)))
	assert pages != nil
	assert pages[0] == u8(0)
	pages[0] = u8(7)
	pages[8191] = u8(9)
	assert mem.protect_pages(pages, size, mem.c_map_read)
	assert pages[0] == u8(7) && pages[8191] == u8(9)
	assert mem.unmap_pages(pages, size)
}

fn test_map_pages_of_bad_fd_fails() {
	assert mem.map_pages(usize(4096), mem.c_map_read, mem.c_map_shared, -1, i64(0)) == nil
}
