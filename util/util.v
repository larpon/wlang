module util

pub fn index(arr []u8, ch u8, offset int, direction i8) int {
	if offset >= arr.len || offset < 0 {
		return -1
	}
	if direction > 0 { // forward
		slice := arr[offset..]
		for i := 0; i < slice.len; i++ {
			if slice[i] == ch {
				return offset + i
			}
		}
	} else { // backward
		slice := arr[..offset]
		for i := slice.len - 1; i >= 0; i-- {
			if slice[i] == ch {
				return i
			}
		}
	}
	return -1
}
