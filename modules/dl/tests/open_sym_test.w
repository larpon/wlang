$import dl

fn test_open_sym() {
	path := $if @os.windows { 'msvcrt.dll' } $else $if @os.macos { '/usr/lib/libSystem.B.dylib' } $else { 'libm.so.6' }
	sym_name := $if @os.windows { 'printf' } $else { 'cos' }
	handle := dl.open(path, dl.c_rtld_now)
	assert handle != nil
	addr :: dl.sym(handle, sym_name)
	assert addr != nil
	missing :: dl.sym(handle, '__w_no_such_symbol__')
	assert missing == nil
	assert dl.close(handle)

	bad :: dl.open('__w_no_such_library__.so', dl.c_rtld_now)
	assert bad == nil
	e :: dl.dlerror()
	assert e.len > 0

	e2 :: dl.dlerror()
	assert e2.len == 0

	h2 := dl.open_opt(path, dl.c_rtld_now) or { panic('open_opt failed: ${err.msg()}') }
	a2 :: dl.sym_opt(h2, sym_name) or { panic('sym_opt failed: ${err.msg()}') }
	assert a2 != nil
	bad2 :: dl.sym_opt(h2, '__w_no_such_symbol__') or { nil }
	assert bad2 == nil
	assert dl.close(h2)

	ext_name :: $if @os.windows { 'libfoo.dll' } $else $if @os.macos { 'libfoo.dylib' } $else { 'libfoo.so' }
	assert dl.get_libname('libfoo') == ext_name
}
