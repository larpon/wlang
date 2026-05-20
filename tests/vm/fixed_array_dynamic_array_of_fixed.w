arr := [][4]f32{}
assert arr.len == 0

arr << [4]f32{}
assert arr.len == 1
assert arr[0].len == 4
assert arr[0][0] == 0.0
assert arr[0][3] == 0.0

arr << [4]f32{1.0, 2.0, 3.0, 4.0}
assert arr.len == 2
assert arr[1].len == 4
assert arr[1][0] == 1.0
assert arr[1][1] == 2.0
assert arr[1][2] == 3.0
assert arr[1][3] == 4.0
