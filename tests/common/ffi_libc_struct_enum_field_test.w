libc :: $system_library 'libc'

enum AudioFormat {
	s16le = 0x8010
	f32le = 0x8120
}

struct Spec {
	format   AudioFormat
	channels int
	freq     int
}

fn malloc(size int) &void $foreign libc
fn free(ptr &void) $foreign libc
fn memcpy(dest &void, src &Spec, n int) &void $foreign libc
fn memcmp(a &void, b &void, n int) int $foreign libc

fn test_ffi_libc_struct_enum_field() {
	s := Spec{format: .s16le, channels: 2, freq: 44100}
	buf := malloc(12)
	memcpy(buf, &s, 12)

	// Expected 12-byte layout:
	// int32 little-endian for each of format=0x8010, channels=2, freq=44100
	want := malloc(12)
	want[0] = 0x10
	want[1] = 0x80
	want[2] = 0
	want[3] = 0
	want[4] = 2
	want[5] = 0
	want[6] = 0
	want[7] = 0
	want[8] = 0x44 // 44100 = 0x0000_AC44
	want[9] = 0xAC
	want[10] = 0
	want[11] = 0

	assert memcmp(buf, want, 12) == 0
	free(buf)
	free(want)
}
