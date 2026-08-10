// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `crc` computes "cyclic redundancy checks"
//
// The `crc32*` functions use CRC-32/ISO-HDLC / 0xEDB88320 polynomial with `0xFFFFFFFF` since it
// is a commonly used CRC - used by ZIP, gzip, PNG and Ethernet (`crc32_string('123456789') == 0xCBF43926`).
//
// The `crc16*` functions use CRC-16/ARC / 0xA001 polynomial with `0x0000`.
// These are CRCs used by LHA/LZH and ARC (`crc16_string('123456789') == 0xBB3D`).
//
// W has these tables as (`::`) constants so those need no setup and no allocation.
//
// ```w
// $import hash.crc
//
// fn main() {
//   println(crc.crc32_string('hello').hex())
// }
// ```
//
// For other polynomials you can get a `Crc32` or a `Crc16` handle. They generate their own tables.
//
// ```w
// c := crc.new_crc32(crc.c_poly_castagnoli) or { panic(err.msg()) }
// println(c.checksum(data).hex())
// c.free()
// ```
$load './crc32.w'
$load './crc16.w'
