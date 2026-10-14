$import mem
$import w.bytecode
$import w.types

fn main() {
	arena := mem.make_arena(cap: 1048576)
	al := arena.allocator()

	assert int(bytecode.OpCode.nil) == 0
	assert int(bytecode.OpCode.return) == 1
	assert bytecode.OpCode(u8(2)) == .return_value
	assert bytecode.instruction_size(.nil) == 1
	assert bytecode.instruction_size(.constant) == 5
	assert bytecode.instruction_size(.call) == 6
	assert bytecode.instruction_size(.call_ffi) == 10
	assert bytecode.instruction_operands(.load) == 2
	assert bytecode.instruction_operands(.zero) == 8

	// Chunk byte writers/readers
	ch := bytecode.new_chunk(al)
	ch.write_op(.constant)
	ch.write_u32(7)
	ch.write_op(.get_local)
	ch.write_u16(515)
	assert ch.code.len == 8
	assert bytecode.OpCode(ch.code[0]) == .constant
	assert ch.read_u32_from(1) == 7
	assert bytecode.OpCode(ch.code[5]) == .get_local
	assert ch.read_u16_from(6) == 515
	ci := ch.add_constant(bytecode.value_of(42))
	assert ci == 0
	assert ch.constants[0].as_int() == 42

	// Value slots
	v := bytecode.value_of(-5)
	assert v.type == .int
	assert v.as_int() == -5
	assert bytecode.numeric_to_i64(v) == -5
	assert v.is_numeric()
	assert v.is_integer()
	assert !v.is_float()
	assert v.kind() == .number
	b := bytecode.value_of(true)
	assert b.as_bool()
	assert b.kind() == .bool
	assert bytecode.c_nil_value.is_null()
	p := bytecode.pointer_value(0, 0)
	assert p.is_null()
	q := bytecode.pointer_value(4096, 0)
	assert !q.is_null()
	assert q.addr() == 4096

	// arithmetic takes the wider operand's type, left if both are equally wide
	l := bytecode.value_of(u8(250))
	r := bytecode.value_of(10)
	sum := l.bit_and(r)
	assert sum.type == .int
	assert bytecode.value_of(u32(1)).bit_or(r).type == .u32
	assert l.subtract(bytecode.value_of(1)).as_u8() == 249
	assert bytecode.value_of(7).divide(bytecode.value_of(2)).as_int() == 3
	assert bytecode.value_of(f64(1.5)).multiply(bytecode.value_of(2)).as_f64() == 3.0
	// `int(-1) >>> 28`
	assert bytecode.value_of(-1).ushr(bytecode.value_of(28)).as_int() == 15
	// negating an unsigned value wraps, like C does
	assert bytecode.value_of(u8(1)).negate().as_u8() == 255
	// comparisons promote signed/unsigned correctly
	assert bytecode.value_of(-1).lt(bytecode.value_of(u64(18446744073709551615))).as_bool()
	assert bytecode.numeric_cmp(bytecode.value_of(3), bytecode.value_of(f64(3.5))) == -1

	// values compare like the host's `Value.==`
	eq_int :bytecode.Value: bytecode.value_of(3)
	eq_u8 :bytecode.Value: bytecode.value_of(u8(3))
	eq_neg :bytecode.Value: bytecode.value_of(-1)
	eq_u64_max :bytecode.Value: bytecode.value_of(u64(18446744073709551615))
	eq_f64 :bytecode.Value: bytecode.value_of(f64(2.0))
	eq_two :bytecode.Value: bytecode.value_of(2)
	assert eq_int == eq_u8
	assert !(eq_neg == eq_u64_max)
	assert eq_f64 == eq_two

	// casts
	assert bytecode.value_of(300).cast_to(.u8).as_u8() == 44
	assert bytecode.value_of(f64(3.9)).cast_to(.int).as_int() == 3
	rp := bytecode.value_of(f32(1.0)).reinterpret_to(.u32)
	assert rp.as_u32() == 1065353216

	// literals
	assert bytecode.value_of(7).literal() == '7'
	assert bytecode.value_of(false).literal() == 'false'
	assert bytecode.c_nil_value.literal() == 'nil'

	// native primitive load/store (C-ABI layout)
	buf := mem.malloc(64)
	bytecode.write_native_primitive(buf, .i16, bytecode.value_of(-1234))
	got := bytecode.read_native_primitive(buf, .i16)
	assert got.type == .i16
	assert got.as_i16() == -1234
	bytecode.write_native_primitive(buf, .f64, bytecode.value_of(f64(2.75)))
	assert bytecode.read_native_primitive(buf, .f64).as_f64() == 2.75
	mem.free(buf)

	// runtime type table
	ts := types.new_types(al)
	rtt := bytecode.make_rt_type_table(ts, al)
	tid_int := ts.add_primitive(.int)
	rt_int := rtt.register_type(tid_int)
	assert rt_int != u16(0)
	assert rtt.get(rt_int).kind == .prim
	assert rtt.size_of(rt_int) == 4
	// registering same type twice returns same id
	assert rtt.register_type(ts.add_primitive(.int)) == rt_int

	rt_string := rtt.register_type(ts.tid_string())
	srt := rtt.get(rt_string)
	assert srt.kind == .string
	assert srt.size == 16
	if sf := srt.field('str') {
		assert sf.offset == 0
	} else {
		assert false
	}
	if lf := srt.field('len') {
		assert lf.offset == 8
	} else {
		assert false
	}

	// struct with C-ABI offsets
	tid_u8 := ts.add_primitive(.u8)
	tid_i64 := ts.add_primitive(.i64)
	fields := []types.TypeField{cap: 2, @allocator: al}
	fields << types.TypeField{ident: 'a', tid: tid_u8}
	fields << types.TypeField{ident: 'b', tid: tid_i64}
	tid_s := ts.add(types.TypeRec{
		kind: .struct_type
		data: types.TypeData{
			st: types.StructData{ident: 'Pt', scope_id: 'global.main', fields: fields}
		}
	})
	rt_s := rtt.register_type(tid_s)
	str_rt := rtt.get(rt_s)
	assert str_rt.kind == .struct
	assert str_rt.kind.is_aggregate()
	assert str_rt.size == 16
	assert str_rt.ident == 'Pt'
	if bf := str_rt.field('b') {
		assert bf.offset == 8
	} else {
		assert false
	}

	// a `&Pt` reference registering
	tid_s_ref := ts.ref_up(tid_s)
	rt_ref := rtt.register_type(tid_s_ref)
	prt := rtt.get(rt_ref)
	assert prt.kind == .ptr
	assert prt.size == 8
	assert prt.elem == rt_s

	// fixed array strides
	tid_fa := ts.add_fixed_array(tid_i64, 3, 0)
	rt_fa := rtt.register_type(tid_fa)
	fart := rtt.get(rt_fa)
	assert fart.kind == .fixed_array
	assert fart.size == 24
	assert fart.len == 3

	// enum registers variants
	evariants := []types.EnumField{cap: 2, @allocator: al}
	evariants << types.EnumField{ident: 'aa', value: 0}
	evariants << types.EnumField{ident: 'bb', value: 7}
	tid_e := ts.add(types.TypeRec{
		kind: .enum_type
		data: types.TypeData{
			en: types.EnumData{ident: 'Ee', scope_id: 'global.main', enum_fields: evariants}
		}
	})
	rt_e := rtt.register_type(tid_e)
	ert := rtt.get(rt_e)
	assert ert.kind == .enum
	assert ert.size == 4
	if bb := ert.field('bb') {
		assert bb.offset == 7
	} else {
		assert false
	}

	println('bytecode OK')
	arena.free()
}
