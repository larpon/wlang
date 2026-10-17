// w:fmt off
{ arr := [1, 2, 3]; arr[1] = 42; assert arr[1] == 42 }
{ arr := [1, 2, 3]; arr[0] = 10; arr[2] = 30; assert arr[0] + arr[2] == 40 }
{ arr := [1.5, 2.5, 3.5]; arr[1] = 9.5; assert arr[1] == 9.5 }
{ arr := [0.0, 0.0, 0.0]; arr[0] = 1.25; arr[2] = 2.75; assert arr[0] + arr[2] == 4.0 }
{ arr := [true, false, true]; arr[1] = true; assert arr[1] == true }
{ arr := [true, true, true]; arr[0] = false; assert arr[0] == false }
{ arr := ['a', 'b', 'c']; arr[2] = 'z'; assert arr[2] == 'z' }
{ arr := ['hi', 'there']; arr[0] = 'hello'; assert arr[0] == 'hello' }

{ arr := [i8(1), 2, 3]; arr[1] = -128; assert arr[1] == -128 }
{ arr := [i16(1), 2, 3]; arr[1] = 42; assert arr[1] == 42 }
{ arr := [i32(1), 2, 3]; arr[1] = 42; assert arr[1] == 42 }
{ arr := [i64(1), 2, 3]; arr[1] = 42; assert arr[1] == 42 }
{ arr := [isize(1), 2, 3]; arr[1] = 42; assert arr[1] == 42 }
{ arr := [u8(1), 2, 3]; arr[1] = 255; assert arr[1] == 255 }
{ arr := [u16(1), 2, 3]; arr[1] = 42; assert arr[1] == 42 }
{ arr := [u32(1), 2, 3]; arr[1] = 42; assert arr[1] == 42 }
{ arr := [u64(1), 2, 3]; arr[1] = 42; assert arr[1] == 42 }
{ arr := [usize(1), 2, 3]; arr[1] = 42; assert arr[1] == 42 }
{ arr := [f32(1.5), 2.5]; arr[1] = 9.5; assert arr[1] == 9.5 }
{ arr := [char(97), char(98)]; arr[1] = char(122); assert arr[1] == char(122) }
{ arr := [`a`, `b`]; arr[1] = `z`; assert arr[1] == `z` }
