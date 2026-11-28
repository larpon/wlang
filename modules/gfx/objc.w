// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import dl
$import mem

// The macOS backends call Cocoa and Metal through the Objective-C runtime of libobjc, loaded with `dl`, so they need
// no headers or link flags and work the same on all W backends. `objc_msgSend` has one `@[c_abi]` alias per method
// signature. `NSPoint` and `NSSize` arguments are passed as two `f64`, the C ABI of a struct of two doubles on amd64
// and arm64, other struct arguments go through `NSInvocation`. Structs returned by methods are read via Key-Value
// Coding as `NSValue`.

c_objc_path :: '/usr/lib/libobjc.A.dylib'
c_objc_foundation_path :: '/System/Library/Frameworks/Foundation.framework/Foundation'
c_objc_invoke_args_max :: 4 // arguments of `ObjC.invoke`

@[c_abi]
alias ObjCPtrFn = fn () &void

@[c_abi]
alias ObjCPtrOfPtrFn = fn (arg &void) &void

@[c_abi]
alias ObjCReleaseFn = fn (arg &void)

@[c_abi]
alias ObjCAllocateClassFn = fn (super_class &void, name &char, extra_bytes usize) &void

@[c_abi]
alias ObjCAddMethodFn = fn (class &void, selector &void, imp &void, types &char) i8

// `objc_msgSend` signatures, the receiver and selector first
@[c_abi]
alias ObjCSendFn = fn (receiver &void, selector &void) &void

@[c_abi]
alias ObjCSendPtrFn = fn (receiver &void, selector &void, arg &void) &void

@[c_abi]
alias ObjCSendPtrPtrFn = fn (receiver &void, selector &void, arg &void, arg2 &void) &void

@[c_abi]
alias ObjCSendPtrPtrPtrFn = fn (receiver &void, selector &void, arg &void, arg2 &void, arg3 &void) &void

@[c_abi]
alias ObjCSendPtrU64Fn = fn (receiver &void, selector &void, arg &void, arg2 u64) &void

@[c_abi]
alias ObjCSendPtrU64U64Fn = fn (receiver &void, selector &void, arg &void, arg2 u64, arg3 u64) &void

@[c_abi]
alias ObjCSendU64Fn = fn (receiver &void, selector &void, arg u64) &void

@[c_abi]
alias ObjCSendU64U64Fn = fn (receiver &void, selector &void, arg u64, arg2 u64) &void

@[c_abi]
alias ObjCSendU64U64U64Fn = fn (receiver &void, selector &void, arg u64, arg2 u64, arg3 u64) &void

@[c_abi]
alias ObjCSendU64U64U64BoolFn = fn (receiver &void, selector &void, arg u64, arg2 u64, arg3 u64, arg4 i8) &void

@[c_abi]
alias ObjCSendU64U64U64PtrU64Fn = fn (receiver &void, selector &void, arg u64, arg2 u64, arg3 u64, arg4 &void, arg5 u64) &void

@[c_abi]
alias ObjCSendBoolFn = fn (receiver &void, selector &void, arg i8) &void

@[c_abi]
alias ObjCSendF64Fn = fn (receiver &void, selector &void, arg f64) &void

@[c_abi]
alias ObjCSendPairFn = fn (receiver &void, selector &void, a f64, b f64) &void

@[c_abi]
alias ObjCSendPtrPairFn = fn (receiver &void, selector &void, arg &void, a f64, b f64) &void

@[c_abi]
alias ObjCGetU64Fn = fn (receiver &void, selector &void) u64

@[c_abi]
alias ObjCGetU64OfPtrFn = fn (receiver &void, selector &void, arg &void) u64

@[c_abi]
alias ObjCGetU64OfU64Fn = fn (receiver &void, selector &void, arg u64) u64

@[c_abi]
alias ObjCGetF64Fn = fn (receiver &void, selector &void) f64

@[c_abi]
alias ObjCNextEventFn = fn (receiver &void, selector &void, mask u64, until_date &void, mode &void, is_dequeue i8) &void

// ObjCRect mirrors `NSRect`, Cocoa screen coordinates have the origin at the bottom left of the primary display.
struct ObjCRect {
	x f64
	y f64
	w f64
	h f64
}

// ObjCPoint mirrors `NSPoint`.
struct ObjCPoint {
	x f64
	y f64
}

// ObjC contains the Objective-C runtime functions and the `objc_msgSend` signatures.
struct ObjC {
	allocator         mem.Allocator
	get_class         ObjCPtrOfPtrFn
	register_selector ObjCPtrOfPtrFn
	allocate_class    ObjCAllocateClassFn
	add_method        ObjCAddMethodFn
	register_class    ObjCReleaseFn
	pool_push         ObjCPtrFn
	pool_pop          ObjCReleaseFn
	send              ObjCSendFn
	send_ptr          ObjCSendPtrFn
	send_ptr_ptr      ObjCSendPtrPtrFn
	send_ptr_ptr_ptr  ObjCSendPtrPtrPtrFn
	send_ptr_u64      ObjCSendPtrU64Fn
	send_ptr_u64_u64  ObjCSendPtrU64U64Fn
	send_u64          ObjCSendU64Fn
	send_u64_u64      ObjCSendU64U64Fn
	send_u64_u64_u64  ObjCSendU64U64U64Fn
	send_texture_desc ObjCSendU64U64U64BoolFn // `texture2DDescriptorWithPixelFormat:width:height:mipmapped:`
	send_draw_indexed ObjCSendU64U64U64PtrU64Fn // `drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:`
	send_bool         ObjCSendBoolFn
	send_f64          ObjCSendF64Fn
	send_pair         ObjCSendPairFn
	send_ptr_pair     ObjCSendPtrPairFn
	get_u64           ObjCGetU64Fn
	get_u64_of_ptr    ObjCGetU64OfPtrFn
	get_u64_of_u64    ObjCGetU64OfU64Fn
	get_f64           ObjCGetF64Fn
	next_event        ObjCNextEventFn
}

fn objc_open_library(path string) !&void {
	handle :: dl.open(path, dl.c_rtld_now)
	if handle == nil {
		return error('gfx: can not load ${path}'@error)
	}
	return handle
}

fn objc_symbol(handle &void, name string) !&void {
	address :: dl.sym(handle, name)
	if address == nil {
		return error('gfx: symbol `${name}` not found'@error)
	}
	return address
}

// objc_load returns the Objective-C runtime with Foundation loaded, `allocator` allocates the C strings of calls.
fn objc_load(allocator mem.Allocator) !ObjC {
	runtime :: objc_open_library(c_objc_path)!
	objc_open_library(c_objc_foundation_path)!
	msg_send :: objc_symbol(runtime, 'objc_msgSend')!
	return ObjC{
		allocator:         allocator
		get_class:         ObjCPtrOfPtrFn(objc_symbol(runtime, 'objc_getClass')!)
		register_selector: ObjCPtrOfPtrFn(objc_symbol(runtime, 'sel_registerName')!)
		allocate_class:    ObjCAllocateClassFn(objc_symbol(runtime, 'objc_allocateClassPair')!)
		add_method:        ObjCAddMethodFn(objc_symbol(runtime, 'class_addMethod')!)
		register_class:    ObjCReleaseFn(objc_symbol(runtime, 'objc_registerClassPair')!)
		pool_push:         ObjCPtrFn(objc_symbol(runtime, 'objc_autoreleasePoolPush')!)
		pool_pop:          ObjCReleaseFn(objc_symbol(runtime, 'objc_autoreleasePoolPop')!)
		send:              ObjCSendFn(msg_send)
		send_ptr:          ObjCSendPtrFn(msg_send)
		send_ptr_ptr:      ObjCSendPtrPtrFn(msg_send)
		send_ptr_ptr_ptr:  ObjCSendPtrPtrPtrFn(msg_send)
		send_ptr_u64:      ObjCSendPtrU64Fn(msg_send)
		send_ptr_u64_u64:  ObjCSendPtrU64U64Fn(msg_send)
		send_u64:          ObjCSendU64Fn(msg_send)
		send_u64_u64:      ObjCSendU64U64Fn(msg_send)
		send_u64_u64_u64:  ObjCSendU64U64U64Fn(msg_send)
		send_texture_desc: ObjCSendU64U64U64BoolFn(msg_send)
		send_draw_indexed: ObjCSendU64U64U64PtrU64Fn(msg_send)
		send_bool:         ObjCSendBoolFn(msg_send)
		send_f64:          ObjCSendF64Fn(msg_send)
		send_pair:         ObjCSendPairFn(msg_send)
		send_ptr_pair:     ObjCSendPtrPairFn(msg_send)
		get_u64:           ObjCGetU64Fn(msg_send)
		get_u64_of_ptr:    ObjCGetU64OfPtrFn(msg_send)
		get_u64_of_u64:    ObjCGetU64OfU64Fn(msg_send)
		get_f64:           ObjCGetF64Fn(msg_send)
		next_event:        ObjCNextEventFn(msg_send)
	}
}

// class_of returns the Objective-C class `name`, or `nil`.
fn (o &ObjC) class_of(name string) &void {
	return o.get_class(&char(name.str))
}

fn (o &ObjC) sel(name string) &void {
	return o.register_selector(&char(name.str))
}

// ns_string returns an autoreleased `NSString` of `text`.
fn (o &ObjC) ns_string(text string) &void {
	c_text :: text.clone(o.allocator)
	ns_text :: o.send_ptr(o.class_of('NSString'), o.sel('stringWithUTF8String:'), &void(c_text.str))
	o.allocator.free(c_text.str)
	return ns_text
}

// is_true returns `true` if `BOOL` method `selector` of `receiver` returns `YES`.
fn (o &ObjC) is_true(receiver &void, selector string) bool {
	// only the low byte of a returned `BOOL` is set
	return (o.get_u64(receiver, o.sel(selector)) & u64(0xff)) != u64(0)
}

fn (o &ObjC) rect_of(receiver &void, key string) ObjCRect {
	rect := ObjCRect{}
	value :: o.send_ptr(receiver, o.sel('valueForKey:'), o.ns_string(key))
	if value != nil {
		o.send_ptr_u64(value, o.sel('getValue:size:'), &void(&rect), u64($sizeof(ObjCRect)))
	}
	return rect
}

fn (o &ObjC) point_of(receiver &void, key string) ObjCPoint {
	point := ObjCPoint{}
	value :: o.send_ptr(receiver, o.sel('valueForKey:'), o.ns_string(key))
	if value != nil {
		o.send_ptr_u64(value, o.sel('getValue:size:'), &void(&point), u64($sizeof(ObjCPoint)))
	}
	return point
}

// invoke calls method `selector` of `receiver` with the first `arg_count` values `args` point to, through
// `NSInvocation`, which passes struct values by the C ABI of the platform.
fn (o &ObjC) invoke(receiver &void, selector string, args [c_objc_invoke_args_max]&void, arg_count int) {
	selector_id :: o.sel(selector)
	signature :: o.send_ptr(receiver, o.sel('methodSignatureForSelector:'), selector_id)
	invocation :: o.send_ptr(o.class_of('NSInvocation'), o.sel('invocationWithMethodSignature:'), signature)
	o.send_ptr(invocation, o.sel('setSelector:'), selector_id)
	o.send_ptr(invocation, o.sel('setTarget:'), receiver)
	// argument 0 is the receiver and 1 the selector
	for i := 0; i < arg_count; i++ {
		o.send_ptr_u64(invocation, o.sel('setArgument:atIndex:'), args[i], u64(i + 2))
	}
	o.send(invocation, o.sel('invoke'))
}

// error_message returns the localized description of `NSError` `error`, allocated via `allocator`.
fn (o &ObjC) error_message(error_object &void, allocator mem.Allocator) string {
	if error_object == nil {
		return 'unknown error'.clone(allocator)
	}
	description :: o.send(o.send(error_object, o.sel('localizedDescription')), o.sel('UTF8String'))
	if description == nil {
		return 'unknown error'.clone(allocator)
	}
	return cstring_to_wstring(&u8(description), allocator)
}
