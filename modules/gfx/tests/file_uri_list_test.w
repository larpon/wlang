// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx

fn test_file_uri_list_paths() {
	a := context.temp_allocator
	uri_list :: '# a comment\r\nfile:///home/w/a%20b.txt\r\nhttps://example.com/x\r\nfile://localhost/tmp/%C3%BC%2f\nFILE:///c\nfile://other/x\r\nfile:relative\n\nfile:/single%zz%4\n'
	paths :: gfx.file_uri_list_paths(uri_list, a)
	assert paths == ['/home/w/a b.txt', '/tmp/ü/', '/c', '/single%zz%4'], paths.str()
	assert gfx.file_uri_list_paths('', a).len == 0
	assert gfx.file_uri_list_paths('file:///no/line/end', a) == ['/no/line/end']
}
