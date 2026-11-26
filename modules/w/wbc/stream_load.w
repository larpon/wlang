// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.bytecode
$import w.types
$import w.vm
$import w.iostream

pub fn load_stream(s &iostream.IOStream, memory &vm.Memory, al mem.Allocator) !LoadedProgram {
	alloc :: __pick_allocator(al, context.@allocator)
	header :WByteCode= s.read_exact(24)!
	magic :: header.u32_be(0)
	ver_major :: header.u16_be(4)
	flags := header.u32_be(8)
	value_width := header[12]
	header.free()
	if magic != c_magic {
		return error('(${@code.file}:${@code.line}) bad magic 0x${magic:x} (expected 0x${c_magic:x})'@error)
	}
	if ver_major != c_version_major {
		return error('(${@code.file}:${@code.line}) major version ${ver_major} not supported (loader = ${c_version_major})'@error)
	}
	verify_host_compat(flags, value_width)!
	has_context :: flag_has(flags, .has_context)

	ctx := &LoadCtx{
		mem:        memory
		ts:         memory.rt_types.types_reg
		strt:       []string{@allocator: alloc}
		idnt:       []string{@allocator: alloc}
		libs:       []types.TypeId{@allocator: alloc}
		ffis:       []bytecode.FFISymbol{@allocator: alloc}
		allocator:  alloc
		@allocator: alloc
	}
	fns := []bytecode.Fn{@allocator: alloc}
	root_idx := -1
	got_root := false

	for {
		tag_bytes :WByteCode= s.read_exact(4)!
		len_bytes :WByteCode= s.read_exact(4)!
		tag :: tag_bytes.u32_be(0)
		ln := int(len_bytes.u32_be(0))
		tag_bytes.free()
		len_bytes.free()
		if tag == c_tag_strt {
			payload :WByteCode: s.read_exact(ln)!
			ctx.strt = payload.read_string_pool(alloc)!
		} else if tag == c_tag_idnt {
			payload :WByteCode: s.read_exact(ln)!
			ctx.idnt = payload.read_string_pool(alloc)!
		} else if tag == c_tag_libs {
			payload :WByteCode: s.read_exact(ln)!
			ctx.libs = payload.read_libs(ctx)!
		} else if tag == c_tag_ffis {
			payload :WByteCode: s.read_exact(ln)!
			ctx.ffis = payload.read_ffis(ctx)!
		} else if tag == c_tag_rtty {
			payload :WByteCode: s.read_exact(ln)!
			payload.read_rt_types(ctx)!
		} else if tag == c_tag_fns_ {
			verifier := StreamVerifier{
				inner: s
			}
			count :: stream_read_varint_verified(&verifier)!
			for _ in 0..count {
				blob_len := int(stream_read_varint_verified(&verifier)!)
				blob := verifier.read_exact(blob_len)!
				f :: blob.decode_fn(ctx, fns)!
				fns << f
			}
			if verifier.read != ln {
				return error('(${@code.file}:${@code.line}) FNS section length mismatch: header=${ln}, read=${verifier.read}'@error)
			}
		} else if tag == c_tag_root {
			rr := Reader{
				buf:       s.read_exact(ln)!
				allocator: alloc
			}
			root_idx = int(rr.read_varint()!)
			got_root = true
			// We now have everything required to execute
			break
		} else if tag == c_tag_end_ {
			break
		} else {
			panic('(${@code.file}:${@code.line}) unexpected section ${tag}')
		}
	}

	if !got_root {
		return error('(${@code.file}:${@code.line}) stream ended before ROOT'@error)
	}
	if root_idx < 0 || root_idx >= fns.len {
		return error('(${@code.file}:${@code.line}) ROOT idx ${root_idx} out of bounds (have ${fns.len} fns)'@error)
	}
	return LoadedProgram{
		closure:     bytecode.Closure{
			fun: fns[root_idx]
		}
		has_context: has_context
	}
}

pub fn save_stream(closure bytecode.Closure, has_context bool, memory &vm.Memory, s &iostream.IOStream, al mem.Allocator) ! {
	bytes := save(closure, has_context, memory, al)!
	s.write_all(bytes)!
	bytes.free()
}

fn stream_read_varint(s &iostream.IOStream) !u64 {
	result := u64(0)
	shift := u32(0)
	for _ in 0..c_varint_max_bytes {
		one := s.read_exact(1)!
		b :: one[0]
		one.free()
		result = result | (u64(b & c_varint_payload_mask) << shift)
		if b & c_varint_cont_bit == 0 {
			return result
		}
		shift += c_varint_payload_bits
	}
	return error('(${@code.file}:${@code.line}) stream varint too long'@error)
}

struct StreamVerifier {
	inner &iostream.IOStream = nil
	read  int
}

fn (v &StreamVerifier) read_exact(n int) !WByteCode {
	buf :WByteCode: v.inner.read_exact(n)!
	v.read += n
	return buf
}

fn stream_read_varint_verified(v &StreamVerifier) !u64 {
	result := u64(0)
	shift := u32(0)
	for _ in 0..c_varint_max_bytes {
		one := v.read_exact(1)!
		b :: one[0]
		one.free()
		result = result | (u64(b & c_varint_payload_mask) << shift)
		if b & c_varint_cont_bit == 0 {
			return result
		}
		shift += c_varint_payload_bits
	}
	return error('(${@code.file}:${@code.line}) stream varint too long'@error)
}
