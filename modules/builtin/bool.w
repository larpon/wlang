// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// str returns `bool` as `string`.
fn (b bool) str() string {
  if b {
    return 'true'
  }
  return 'false'
}
