$import mem
$import os

fn eq(got string, want string) {
	if got != want {
		println('got "${got}", want "${want}"')
	}
	assert got == want
}

fn test_join_path(a mem.Allocator) {
	eq(os.join_path('', '', '', a), '')
	eq(os.join_path('', '', a), '')
	eq(os.join_path('', a), '')
	eq(os.join_path('b', '', '', a), 'b')
	eq(os.join_path('b', '', a), 'b')
	eq(os.join_path('b', a), 'b')
	eq(os.join_path('', '', './b', a), 'b')
	eq(os.join_path('', '', '/b', a), 'b')
	eq(os.join_path('', '', 'b', a), 'b')
	eq(os.join_path('', './b', a), 'b')
	eq(os.join_path('', '/b', a), 'b')
	eq(os.join_path('', 'b', a), 'b')
	$if @os.windows {
		eq(os.join_path('./b', '', a), '.\\b')
		eq(os.join_path('/b', '', a), '\\b')
		eq(os.join_path('./a', './b', a), '.\\a\\b')
		eq(os.join_path('/', 'test', a), '\\test')
		eq(os.join_path('v', 'vlib', 'os', a), 'v\\vlib\\os')
		eq(os.join_path('', 'f1', 'f2', a), 'f1\\f2')
		eq(os.join_path('v', '', 'dir', a), 'v\\dir')
		eq(os.join_path('foo\\bar', '.\\file.txt', a), 'foo\\bar\\file.txt')
		eq(os.join_path('foo/bar', './file.txt', a), 'foo\\bar\\file.txt')
		eq(os.join_path('/opt/v', './x', a), '\\opt\\v\\x')
		eq(os.join_path('v', 'foo/bar', 'dir', a), 'v\\foo\\bar\\dir')
		eq(os.join_path('v', 'foo/bar\\baz', '/dir', a), 'v\\foo\\bar\\baz\\dir')
		eq(os.join_path('C:', 'f1\\..', 'f2', a), 'C:\\f1\\..\\f2')
	} $else {
		eq(os.join_path('./b', '', a), './b')
		eq(os.join_path('/b', '', a), '/b')
		eq(os.join_path('./a', './b', a), './a/b')
		eq(os.join_path('/', 'test', a), '/test')
		eq(os.join_path('v', 'vlib', 'os', a), 'v/vlib/os')
		eq(os.join_path('', 'f1', 'f2', a), 'f1/f2')
		eq(os.join_path('v', '', 'dir', a), 'v/dir')
		eq(os.join_path('/foo/bar', './file.txt', a), '/foo/bar/file.txt')
		eq(os.join_path('foo/bar', './file.txt', a), 'foo/bar/file.txt')
		eq(os.join_path('/opt/v', './x', a), '/opt/v/x')
		eq(os.join_path('/foo/bar', './.././file.txt', a), '/foo/bar/../file.txt')
		eq(os.join_path('v', 'foo/bar\\baz', '/dir', a), 'v/foo/bar/baz/dir')
	}
}

fn test_join_path_single(a mem.Allocator) {
	eq(os.join_path_single('', '', a), '')
	eq(os.join_path_single('', './b', a), 'b')
	eq(os.join_path_single('', '/b', a), 'b')
	eq(os.join_path_single('', 'b', a), 'b')
	eq(os.join_path_single('b', '', a), 'b')
	$if @os.windows {
		eq(os.join_path_single('./b', '', a), '.\\b')
		eq(os.join_path_single('/b', '', a), '\\b')
		eq(os.join_path_single('/foo/bar', './file.txt', a), '\\foo\\bar\\file.txt')
		eq(os.join_path_single('/', 'test', a), '\\test')
		eq(os.join_path_single('foo\\bar', '.\\file.txt', a), 'foo\\bar\\file.txt')
		eq(os.join_path_single('/opt/v', './x', a), '\\opt\\v\\x')
	} $else {
		eq(os.join_path_single('./b', '', a), './b')
		eq(os.join_path_single('/b', '', a), '/b')
		eq(os.join_path_single('/foo/bar', './file.txt', a), '/foo/bar/file.txt')
		eq(os.join_path_single('/', 'test', a), '/test')
		eq(os.join_path_single('foo/bar', './file.txt', a), 'foo/bar/file.txt')
		eq(os.join_path_single('/opt/v', './x', a), '/opt/v/x')
		eq(os.join_path_single('./a', './b', a), './a/b')
		eq(os.join_path_single('a', './b', a), 'a/b')
	}
}

// TODO: convert to W `_test.w` when ready...
fn main() {
	arena := mem.make_arena(64 * 1024)
	a :: arena.allocator()
	test_join_path(a)
	test_join_path_single(a)
	arena.free()
	println('ok')
}
