// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

struct string {
	str &u8
	len u32
}

fn (s string) substr(start int, end int) string {
  // TODO: make context work in builtin
  // context.user_index = 5
  // push_context {
  //   context.user_index = 50
  //   assert read_context() == 50
  // }
  // assert read_context() == 5
	slen := end - start
	new_str := mem.malloc(slen + 1)
	mem.memcpy(new_str, s.str + start, slen)
	new_str[slen] = 0
	return string{str: new_str, len: slen}
}
