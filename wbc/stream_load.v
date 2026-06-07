// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module wbc

import w.bytecode as bc
import w.vm
import w.iostream

pub fn load_stream(mut s iostream.IOStream, mut mem vm.Memory) !LoadedProgram {
	header := WByteCode(s.read_exact(24)!)
	magic := header.u32_be(0)
	if magic != c_magic {
		return error('(${@FILE_LINE}) bad magic 0x${magic.hex()} (expected 0x${c_magic.hex()})')
	}
	ver_major := header.u16_be(4)
	if ver_major != c_version_major {
		return error('(${@FILE_LINE}) major version ${ver_major} not supported (loader = ${c_version_major})')
	}
	flags := unsafe { Flag(header.u32_be(8)) }
	value_width := header[12]
	verify_host_compat(flags, value_width)!
	has_context := flags.has(.has_context)

	mut ctx := &LoadCtx{
		mem: mem
	}
	mut fns := []bc.Fn{}
	mut root_idx := -1
	mut got_root := false

	for {
		tag_bytes := WByteCode(s.read_exact(4)!)
		len_bytes := WByteCode(s.read_exact(4)!)
		tag := tag_bytes.u32_be(0)
		ln := int(len_bytes.u32_be(0))
		match tag {
			c_tag_strt {
				payload := WByteCode(s.read_exact(ln)!)
				ctx.strt = payload.read_string_pool()!
			}
			c_tag_idnt {
				payload := WByteCode(s.read_exact(ln)!)
				ctx.idnt = payload.read_string_pool()!
			}
			c_tag_libs {
				payload := WByteCode(s.read_exact(ln)!)
				ctx.libs = payload.read_libs(ctx.strt)!
			}
			c_tag_ffis {
				payload := WByteCode(s.read_exact(ln)!)
				ctx.ffis = payload.read_ffis(mut ctx)!
			}
			c_tag_enum {
				payload := WByteCode(s.read_exact(ln)!)
				ctx.enums = payload.read_enums(ctx.idnt)!
			}
			c_tag_fns_ {
				mut verifier := &StreamVerifier{
					inner: s
				}
				count := stream_read_varint_verified(mut verifier)!
				for _ in 0 .. count {
					blob_len := int(stream_read_varint_verified(mut verifier)!)
					blob := verifier.read_exact(blob_len)!
					f := blob.decode_fn(mut ctx, fns)!
					fns << f
				}
				if verifier.read != ln {
					return error('(${@FILE_LINE}) FNS section length mismatch: header=${ln}, read=${verifier.read}')
				}
			}
			c_tag_root {
				payload := s.read_exact(ln)!
				mut rr := Reader{
					buf: payload
				}
				root_idx = int(rr.read_varint()!)
				got_root = true
				// We now have everything required to execute
				break
			}
			c_tag_end_ {
				break
			}
			else {
				panic('(${@FILE_LINE}) unexpected section ${tag}')
				//_ := s.read_exact(ln)!
			}
		}
	}

	if !got_root {
		return error('(${@FILE_LINE}) stream ended before ROOT')
	}
	if root_idx < 0 || root_idx >= fns.len {
		return error('(${@FILE_LINE}) ROOT idx ${root_idx} out of bounds (have ${fns.len} fns)')
	}
	return LoadedProgram{
		closure:     bc.Closure{
			fun: fns[root_idx]
		}
		has_context: has_context
	}
}

pub fn save_stream(closure bc.Closure, has_context bool, mem &vm.Memory, mut s iostream.IOStream) ! {
	bytes := save(closure, has_context, mem)!
	s.write_all(bytes)!
}

fn stream_read_varint(mut s iostream.IOStream) !u64 {
	mut result := u64(0)
	mut shift := u32(0)
	for _ in 0 .. c_varint_max_bytes {
		one := s.read_exact(1)!
		b := one[0]
		result |= u64(b & c_varint_payload_mask) << shift
		if b & c_varint_cont_bit == 0 {
			return result
		}
		shift += c_varint_payload_bits
	}
	return error('(${@FILE_LINE}) stream varint too long')
}

struct StreamVerifier {
mut:
	inner &iostream.IOStream
	read  int
}

fn (mut v StreamVerifier) read_exact(n int) !WByteCode {
	buf := v.inner.read_exact(n)!
	v.read += n
	return buf
}

fn stream_read_varint_verified(mut v StreamVerifier) !u64 {
	mut result := u64(0)
	mut shift := u32(0)
	for _ in 0 .. c_varint_max_bytes {
		one := v.read_exact(1)!
		b := one[0]
		result |= u64(b & c_varint_payload_mask) << shift
		if b & c_varint_cont_bit == 0 {
			return result
		}
		shift += c_varint_payload_bits
	}
	return error('(${@FILE_LINE}) stream varint too long')
}
