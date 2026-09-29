// ffi.h declares the subset of the libffi API the W VM calls, implemented by `wasm_rt.c`.
// The VM passes the buffers like to libffi (see `wasm_rt.c`), so every parameter is untyped.
#ifndef W_WASM_FFI_H
#define W_WASM_FFI_H

#define FFI_OK 0
#define FFI_DEFAULT_ABI 1

int ffi_prep_cif(void *cif, int abi, unsigned nargs, void *rtype, void *atypes);
void ffi_call(void *cif, void *fn, void *rvalue, void *avalue);
// Closures (W fns passed to C as callbacks) need executable memory, the browser has none: `ffi_closure_alloc`
// returns `NULL` and the VM reports the callback as unsupported.
void *ffi_closure_alloc(unsigned long size, void **code);
void ffi_closure_free(void *closure);
int ffi_prep_closure_loc(void *closure, void *cif, void *fun, void *user_data, void *codeloc);
#endif
