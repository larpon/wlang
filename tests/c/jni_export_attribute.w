@[jni_export: 'io.w.Natives.add']
fn add(env &void, cls &void, x int, y int) int {
	return x + y
}

@[jni_export: 'io/w_x/Foo.bär']
fn escaped(env &void, cls &void) int {
	return 7
}

fn exported_add(env &void, cls &void, x int, y int) int $foreign libc 'Java_io_w_Natives_add'
fn exported_escaped(env &void, cls &void) int $foreign libc 'Java_io_w_1x_Foo_b_000e4r'

fn main() {
	assert exported_add(nil, nil, 2, 3) == 5
	assert exported_escaped(nil, nil) == 7
}
