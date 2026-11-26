// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import encoding.binary

// constant pool tags
c_cp_utf8 :: 1 // `CONSTANT_Utf8`
c_cp_integer :: 3 // `CONSTANT_Integer`
c_cp_float :: 4 // `CONSTANT_Float`
c_cp_long :: 5 // `CONSTANT_Long`
c_cp_double :: 6 // `CONSTANT_Double`
c_cp_class :: 7 // `CONSTANT_Class`
c_cp_string :: 8 // `CONSTANT_String`
c_cp_fieldref :: 9 // `CONSTANT_Fieldref`
c_cp_methodref :: 10 // `CONSTANT_Methodref`
c_cp_interface_methodref :: 11 // `CONSTANT_InterfaceMethodref`
c_cp_name_and_type :: 12 // `CONSTANT_NameAndType`
c_cp_method_handle :: 15 // `CONSTANT_MethodHandle`
c_cp_method_type :: 16 // `CONSTANT_MethodType`
c_cp_dynamic :: 17 // `CONSTANT_Dynamic`
c_cp_invoke_dynamic :: 18 // `CONSTANT_InvokeDynamic`
c_cp_module :: 19 // `CONSTANT_Module`
c_cp_package :: 20 // `CONSTANT_Package`

// access flags
c_acc_public :: 0x0001
c_acc_private :: 0x0002
c_acc_static :: 0x0008
c_acc_final :: 0x0010
c_acc_synchronized :: 0x0020 // `ACC_SUPER` on classes
c_acc_native :: 0x0100
c_acc_interface :: 0x0200
c_acc_abstract :: 0x0400
c_acc_synthetic :: 0x1000
c_acc_constructor :: 0x10000
c_acc_declared_synchronized :: 0x20000 // dex flag of a `synchronized` method with code

c_visibility_runtime :: u8(1)
c_visibility_system :: u8(2)

// `encoded_value` types
c_value_byte :: u8(0x00)
c_value_short :: u8(0x02)
c_value_char :: u8(0x03)
c_value_int :: u8(0x04)
c_value_long :: u8(0x06)
c_value_float :: u8(0x10)
c_value_double :: u8(0x11)
c_value_string :: u8(0x17)
c_value_type :: u8(0x18)
c_value_field :: u8(0x19)
c_value_method :: u8(0x1a)
c_value_enum :: u8(0x1b)
c_value_array :: u8(0x1c)
c_value_annotation :: u8(0x1d) // `encoded_annotation`
c_value_null :: u8(0x1e)
c_value_boolean :: u8(0x1f)

struct CpEntry {
	tag         int
	utf8_text   string
	index1      int // first index of reference entry, `MethodHandle` reference kind
	index2      int // second index of reference entry
	number_bits u64
}

struct ExceptionEntry {
	start      int
	end        int
	handler    int
	catch_type string // internal class name, empty for all exceptions
}

struct LineEntry {
	pc   int
	line int
}

struct Code {
	max_stack  int
	max_locals int
	bytes      []u8
	handlers   []ExceptionEntry
	lines      []LineEntry
}

// EValue is a dex `encoded_value`
struct EValue {
	kind         u8 // `c_value_*`
	bits         u64
	text         string // string, type descriptor
	member_owner string
	member_name  string
	member_desc  string
	values       []EValue
	annotations  []DexAnnotation // annotation of `c_value_annotation`
}

struct DexAnnotation {
	visibility u8
	type_desc  string
	names      []string
	values     []EValue
}

struct FieldInfo {
	access      int
	name        string
	desc        string
	has_value   bool
	value       EValue
	annotations []DexAnnotation
}

struct MethodInfo {
	access            int
	name              string
	desc              string
	has_code          bool
	code              Code
	annotations       []DexAnnotation
	param_annotations [][]DexAnnotation
}

struct BootstrapMethod {
	handle_index int
	arg_indexes  []int
}

struct InnerClassEntry {
	inner  string
	outer  string
	name   string
	access int
}

// ClassFile represents a parsed Java `.class` file.
struct ClassFile {
	cp                    []CpEntry
	access                int
	name                  string // internal name, `a/b/C`
	super_name            string // empty for `java/lang/Object`
	interfaces            []string
	fields                []FieldInfo
	methods               []MethodInfo
	source_file           string
	signature             string
	inner_classes         []InnerClassEntry
	enclosing_class       string
	enclosing_method_name string
	enclosing_method_desc string
	bootstrap_methods     []BootstrapMethod
	annotations           []DexAnnotation
}

fn (c &ClassFile) cp_utf8(index int) string {
	if index <= 0 || index >= c.cp.len {
		return ''
	}
	return c.cp[index].utf8_text
}

fn (c &ClassFile) cp_class_name(index int) string {
	if index <= 0 || index >= c.cp.len || c.cp[index].tag != c_cp_class {
		return ''
	}
	return c.cp_utf8(c.cp[index].index1)
}

struct MemberRef {
	owner string
	name  string
	desc  string
}

fn (c &ClassFile) cp_member(index int) MemberRef {
	entry :: c.cp[index]
	nat :: c.cp[entry.index2]
	owner :: if entry.tag == c_cp_invoke_dynamic { '' } else { c.cp_class_name(entry.index1) }
	return MemberRef{
		owner: owner
		name:  c.cp_utf8(nat.index1)
		desc:  c.cp_utf8(nat.index2)
	}
}

fn parse_class(data []u8, a mem.Allocator) !ClassFile {
	r := binary.Reader{
		data:  data
		order: .big
	}
	if r.read_u32()! != u32(0xcafebabe) {
		return error('not a class file (bad magic)')
	}
	r.skip(2)!
	major :: int(r.read_u16()!)
	if major > 61 {
		return error('class file version ${major} is not supported'@error)
	}
	c := ClassFile{
		cp: []CpEntry{@allocator: a}
	}
	count :: int(r.read_u16()!)
	c.cp << CpEntry{}
	for c.cp.len < count {
		tag :: int(r.read_u8()!)
		e := CpEntry{
			tag: tag
		}
		match tag {
			c_cp_utf8 {
				e.utf8_text = r.read_bytes(int(r.read_u16()!))!.bytestr(a)
			}
			c_cp_integer, c_cp_float {
				e.number_bits = u64(r.read_u32()!)
			}
			c_cp_long, c_cp_double {
				high :: u64(r.read_u32()!)
				e.number_bits = (high << 32) | u64(r.read_u32()!)
			}
			c_cp_class, c_cp_string, c_cp_method_type, c_cp_module, c_cp_package {
				e.index1 = int(r.read_u16()!)
			}
			c_cp_fieldref, c_cp_methodref, c_cp_interface_methodref, c_cp_name_and_type, c_cp_dynamic, c_cp_invoke_dynamic {
				e.index1 = int(r.read_u16()!)
				e.index2 = int(r.read_u16()!)
			}
			c_cp_method_handle {
				e.index1 = int(r.read_u8()!)
				e.index2 = int(r.read_u16()!)
			}
			else {
				return error('bad constant pool tag ${tag}'@error)
			}
		}
		c.cp << e
		if tag == c_cp_long || tag == c_cp_double {
			c.cp << CpEntry{}
		}
	}
	c.access = int(r.read_u16()!)
	c.name = c.cp_class_name(int(r.read_u16()!))
	c.super_name = c.cp_class_name(int(r.read_u16()!))
	c.interfaces = []string{@allocator: a}
	interface_count :: int(r.read_u16()!)
	for _ in 0..interface_count {
		c.interfaces << c.cp_class_name(int(r.read_u16()!))
	}
	c.fields = []FieldInfo{@allocator: a}
	field_count :: int(r.read_u16()!)
	for _ in 0..field_count {
		f := FieldInfo{
			access:      int(r.read_u16()!)
			name:        c.cp_utf8(int(r.read_u16()!))
			desc:        c.cp_utf8(int(r.read_u16()!))
			annotations: []DexAnnotation{@allocator: a}
		}
		attr_count :: int(r.read_u16()!)
		for _ in 0..attr_count {
			attr_name :: c.cp_utf8(int(r.read_u16()!))
			attr_len :: int(r.read_u32()!)
			end :: r.position + attr_len
			if attr_name == 'ConstantValue' {
				f.has_value = true
				f.value = c.constant_value(int(r.read_u16()!), f.desc, a)
			} else if attr_name == 'RuntimeVisibleAnnotations' {
				c.read_annotations(&r, &f.annotations, a)!
			}
			r.position = end
		}
		c.fields << f
	}
	c.methods = []MethodInfo{@allocator: a}
	method_count :: int(r.read_u16()!)
	for _ in 0..method_count {
		m := MethodInfo{
			access:            int(r.read_u16()!)
			name:              c.cp_utf8(int(r.read_u16()!))
			desc:              c.cp_utf8(int(r.read_u16()!))
			annotations:       []DexAnnotation{@allocator: a}
			param_annotations: [][]DexAnnotation{@allocator: a}
		}
		attr_count :: int(r.read_u16()!)
		for _ in 0..attr_count {
			attr_name :: c.cp_utf8(int(r.read_u16()!))
			attr_len :: int(r.read_u32()!)
			end :: r.position + attr_len
			if attr_name == 'Code' {
				m.has_code = true
				m.code = c.read_code(&r, a)!
			} else if attr_name == 'RuntimeVisibleAnnotations' {
				c.read_annotations(&r, &m.annotations, a)!
			} else if attr_name == 'RuntimeVisibleParameterAnnotations' {
				param_count :: int(r.read_u8()!)
				for _ in 0..param_count {
					list := []DexAnnotation{@allocator: a}
					c.read_annotations(&r, &list, a)!
					m.param_annotations << list
				}
			} else if attr_name == 'Exceptions' {
				throws := []EValue{@allocator: a}
				exception_count :: int(r.read_u16()!)
				for _ in 0..exception_count {
					throws << EValue{
						kind: c_value_type
						text: type_desc(c.cp_class_name(int(r.read_u16()!)), a)
					}
				}
				m.annotations << system_annotation('Ldalvik/annotation/Throws;', 'value', EValue{
					kind:   c_value_array
					values: throws
				}, a)
			} else if attr_name == 'Signature' {
				m.annotations << signature_annotation(c.cp_utf8(int(r.read_u16()!)), a)
			}
			r.position = end
		}
		c.methods << m
	}
	c.inner_classes = []InnerClassEntry{@allocator: a}
	c.bootstrap_methods = []BootstrapMethod{@allocator: a}
	c.annotations = []DexAnnotation{@allocator: a}
	attr_count :: int(r.read_u16()!)
	for _ in 0..attr_count {
		attr_name :: c.cp_utf8(int(r.read_u16()!))
		attr_len :: int(r.read_u32()!)
		end :: r.position + attr_len
		match attr_name {
			'SourceFile' {
				c.source_file = c.cp_utf8(int(r.read_u16()!))
			}
			'Signature' {
				c.signature = c.cp_utf8(int(r.read_u16()!))
			}
			'InnerClasses' {
				inner_count :: int(r.read_u16()!)
				for _ in 0..inner_count {
					c.inner_classes << InnerClassEntry{
						inner:  c.cp_class_name(int(r.read_u16()!))
						outer:  c.cp_class_name(int(r.read_u16()!))
						name:   c.cp_utf8(int(r.read_u16()!))
						access: int(r.read_u16()!)
					}
				}
			}
			'EnclosingMethod' {
				c.enclosing_class = c.cp_class_name(int(r.read_u16()!))
				nat_index :: int(r.read_u16()!)
				if nat_index != 0 {
					c.enclosing_method_name = c.cp_utf8(c.cp[nat_index].index1)
					c.enclosing_method_desc = c.cp_utf8(c.cp[nat_index].index2)
				}
			}
			'BootstrapMethods' {
				bootstrap_count :: int(r.read_u16()!)
				for _ in 0..bootstrap_count {
					b := BootstrapMethod{
						handle_index: int(r.read_u16()!)
						arg_indexes:  []int{@allocator: a}
					}
					arg_count :: int(r.read_u16()!)
					for _ in 0..arg_count {
						b.arg_indexes << int(r.read_u16()!)
					}
					c.bootstrap_methods << b
				}
			}
			'RuntimeVisibleAnnotations' {
				c.read_annotations(&r, &c.annotations, a)!
			}
			else {}
		}
		r.position = end
	}
	// the last attribute can end past the data without a read after it
	if r.position > r.data.len {
		return error('truncated class file')
	}
	return c
}

fn (c &ClassFile) read_code(r &binary.Reader, a mem.Allocator) !Code {
	code := Code{
		max_stack:  int(r.read_u16()!)
		max_locals: int(r.read_u16()!)
		handlers:   []ExceptionEntry{@allocator: a}
		lines:      []LineEntry{@allocator: a}
	}
	code_len :: int(r.read_u32()!)
	if code_len <= 0 || code_len > r.remaining() {
		return error('bad code length')
	}
	code.bytes = r.read_bytes(code_len)!.clone(a)
	handler_count :: int(r.read_u16()!)
	for _ in 0..handler_count {
		code.handlers << ExceptionEntry{
			start:      int(r.read_u16()!)
			end:        int(r.read_u16()!)
			handler:    int(r.read_u16()!)
			catch_type: c.cp_class_name(int(r.read_u16()!))
		}
	}
	attr_count :: int(r.read_u16()!)
	for _ in 0..attr_count {
		attr_name :: c.cp_utf8(int(r.read_u16()!))
		attr_len :: int(r.read_u32()!)
		end :: r.position + attr_len
		if attr_name == 'LineNumberTable' {
			line_count :: int(r.read_u16()!)
			for _ in 0..line_count {
				code.lines << LineEntry{
					pc:   int(r.read_u16()!)
					line: int(r.read_u16()!)
				}
			}
		}
		r.position = end
	}
	return code
}

fn (c &ClassFile) constant_value(index int, desc string, a mem.Allocator) EValue {
	e :: c.cp[index]
	if e.tag == c_cp_string {
		return EValue{
			kind: c_value_string
			text: c.cp_utf8(e.index1)
		}
	}
	kind :: match desc[0] {
		`Z` { c_value_boolean }
		`B` { c_value_byte }
		`S` { c_value_short }
		`C` { c_value_char }
		`J` { c_value_long }
		`F` { c_value_float }
		`D` { c_value_double }
		else { c_value_int }
	}
	return EValue{
		kind: kind
		bits: e.number_bits
	}
}

fn (c &ClassFile) read_annotations(r &binary.Reader, list &[]DexAnnotation, a mem.Allocator) ! {
	count :: int(r.read_u16()!)
	for _ in 0..count {
		list << c.read_annotation(r, c_visibility_runtime, a)!
	}
}

fn (c &ClassFile) read_annotation(r &binary.Reader, visibility u8, a mem.Allocator) !DexAnnotation {
	annotation := DexAnnotation{
		visibility: visibility
		type_desc:  c.cp_utf8(int(r.read_u16()!))
		names:      []string{@allocator: a}
		values:     []EValue{@allocator: a}
	}
	count :: int(r.read_u16()!)
	for _ in 0..count {
		annotation.names << c.cp_utf8(int(r.read_u16()!))
		annotation.values << c.read_element_value(r, a)!
	}
	return annotation
}

fn (c &ClassFile) read_element_value(r &binary.Reader, a mem.Allocator) !EValue {
	tag :: int(r.read_u8()!)
	match u8(tag) {
		`B`, `C`, `I`, `S`, `Z`, `J`, `F`, `D` {
			e :: c.cp[int(r.read_u16()!)]
			kind :: match u8(tag) {
				`B` { c_value_byte }
				`C` { c_value_char }
				`S` { c_value_short }
				`Z` { c_value_boolean }
				`J` { c_value_long }
				`F` { c_value_float }
				`D` { c_value_double }
				else { c_value_int }
			}
			return EValue{
				kind: kind
				bits: e.number_bits
			}
		}
		`s` {
			return EValue{
				kind: c_value_string
				text: c.cp_utf8(int(r.read_u16()!))
			}
		}
		`e` {
			enum_desc :: c.cp_utf8(int(r.read_u16()!))
			return EValue{
				kind:         c_value_enum
				member_owner: internal_name(enum_desc, a)
				member_name:  c.cp_utf8(int(r.read_u16()!))
				member_desc:  enum_desc
			}
		}
		`c` {
			return EValue{
				kind: c_value_type
				text: c.cp_utf8(int(r.read_u16()!))
			}
		}
		`@` {
			nested := []DexAnnotation{@allocator: a}
			nested << c.read_annotation(r, c_visibility_runtime, a)!
			return EValue{
				kind:        c_value_annotation
				annotations: nested
			}
		}
		`[` {
			values := []EValue{@allocator: a}
			count :: int(r.read_u16()!)
			for _ in 0..count {
				values << c.read_element_value(r, a)!
			}
			return EValue{
				kind:   c_value_array
				values: values
			}
		}
		else {
			return error('bad annotation element value tag ${tag}'@error)
		}
	}
}

fn system_annotation(type_desc string, name string, value EValue, a mem.Allocator) DexAnnotation {
	annotation := DexAnnotation{
		visibility: c_visibility_system
		type_desc:  type_desc
		names:      []string{@allocator: a}
		values:     []EValue{@allocator: a}
	}
	annotation.names << name
	annotation.values << value
	return annotation
}

fn signature_annotation(signature string, a mem.Allocator) DexAnnotation {
	parts := []EValue{@allocator: a}
	parts << EValue{
		kind: c_value_string
		text: signature
	}
	return system_annotation('Ldalvik/annotation/Signature;', 'value', EValue{
		kind:   c_value_array
		values: parts
	}, a)
}

fn type_desc(name string, a mem.Allocator) string {
	if name.len > 0 && name[0] == `[` {
		return name
	}
	return 'L${name};'@(a)
}

fn internal_name(desc string, a mem.Allocator) string {
	if desc.len > 2 && desc[0] == `L` {
		return desc.substr(1, int(desc.len) - 1, a)
	}
	return desc
}
