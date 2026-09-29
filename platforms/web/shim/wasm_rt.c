// wasm_rt.c is the browser runtime of the Emscripten (`-os wasm32_emcc`) build of the W compiler.
// It replaces what the VM gets from the OS on a desktop: `dlopen`/`dlsym` over a static symbol
// table instead of shared libraries, and the libffi subset the VM calls `$foreign` fns through.
//
// The VM writes libffi data (type descriptors, argument type and value arrays) like libffi on any
// 32-bit host: pointer sized cells. Each argument value has an 8 byte slot, pointers are written
// to it as 64-bit little endian values.
#include <ctype.h>
#include <dirent.h>
#include <emscripten.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <netdb.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/uio.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#include "ffi.h"

// ---------------------------------------------------------------------------------------------
// libffi subset

// wffi_type is libffi's `ffi_type`.
typedef struct wffi_type {
	size_t size;
	uint16_t alignment;
	uint16_t type;
	struct wffi_type **elements; // NUL terminated
} wffi_type;

// wffi_cif is the `ffi_cif` the VM hands to `ffi_prep_cif`, it has room for 64 bytes.
typedef struct {
	uint32_t nargs;
	uint32_t pad;
	wffi_type **atypes;
	wffi_type *rtype;
} wffi_cif;

enum {
	WFFI_VOID = 0,
	WFFI_FLOAT = 2,
	WFFI_DOUBLE = 3,
	WFFI_UINT8 = 5,
	WFFI_SINT8 = 6,
	WFFI_UINT16 = 7,
	WFFI_SINT16 = 8,
	WFFI_UINT32 = 9,
	WFFI_SINT32 = 10,
	WFFI_UINT64 = 11,
	WFFI_SINT64 = 12,
	WFFI_STRUCT = 13,
	WFFI_POINTER = 14,
};

#define WFFI_TYPE(ident, sz, kind) wffi_type ident = {sz, sz, kind, NULL}
WFFI_TYPE(wffi_type_void, 1, WFFI_VOID);
WFFI_TYPE(wffi_type_uint8, 1, WFFI_UINT8);
WFFI_TYPE(wffi_type_sint8, 1, WFFI_SINT8);
WFFI_TYPE(wffi_type_uint16, 2, WFFI_UINT16);
WFFI_TYPE(wffi_type_sint16, 2, WFFI_SINT16);
WFFI_TYPE(wffi_type_uint32, 4, WFFI_UINT32);
WFFI_TYPE(wffi_type_sint32, 4, WFFI_SINT32);
WFFI_TYPE(wffi_type_uint64, 8, WFFI_UINT64);
WFFI_TYPE(wffi_type_sint64, 8, WFFI_SINT64);
WFFI_TYPE(wffi_type_float, 4, WFFI_FLOAT);
WFFI_TYPE(wffi_type_double, 8, WFFI_DOUBLE);
WFFI_TYPE(wffi_type_pointer, 4, WFFI_POINTER);

int ffi_prep_cif(void *cif, int abi, unsigned nargs, void *rtype, void *atypes) {
	(void)abi;
	wffi_cif *c = (wffi_cif *)cif;
	c->nargs = nargs;
	c->atypes = (wffi_type **)atypes;
	c->rtype = (wffi_type *)rtype;
	return FFI_OK;
}

// Argument kinds `wffi_js_call` converts from, one per argument slot.
enum { WK_INT = 0, WK_FLOAT = 1, WK_DOUBLE = 2 };

// wffi_js_call calls the wasm table function `fn` with `nargs` argument slots. Each slot holds an
// integer (`WK_INT`, 64-bit) or a float (`WK_FLOAT`/`WK_DOUBLE`, stored as a double), converted
// to the parameter types of the function's real wasm signature (see `web/src/wasm_sigs.js`).
// The result is written to `rvalue`: integers widened to 64 bits, floats in their own size.
// `sret` passes `rvalue` as a leading hidden argument (a struct return).
EM_JS(void, wffi_js_call, (void *fn, int nargs, const uint8_t *kinds, const void *slots, void *rvalue, int sret), {
	const f = wasmTable.get(fn);
	if (!f) {
		throw new Error('W FFI: no function at table index ' + fn);
	}
	const sig = tableFunctionSignature(f);
	const dv = new DataView(HEAPU8.buffer);
	const args = [];
	let p = 0;
	if (sret) {
		args.push(sig.params[0] === 'j' ? BigInt(rvalue) : rvalue);
		p = 1;
	}
	for (let i = 0; i < nargs; i++, p++) {
		const kind = HEAPU8[kinds + i];
		const off = slots + i * 8;
		const t = sig.params[p];
		if (kind === 0) {
			const v = dv.getBigInt64(off, true);
			if (t === 'i') args.push(Number(BigInt.asIntN(32, v)));
			else if (t === 'j') args.push(v);
			else args.push(Number(v));
		} else {
			const v = dv.getFloat64(off, true);
			if (t === 'i') args.push(v | 0);
			else if (t === 'j') args.push(BigInt(Math.trunc(v)));
			else args.push(v);
		}
	}
	const r = f(...args);
	if (!rvalue || sret || sig.results.length === 0) {
		return;
	}
	// the call may have grown the memory, which detaches the buffer of `dv`
	const rdv = new DataView(HEAPU8.buffer);
	const rt = sig.results[0];
	if (rt === 'i') rdv.setBigInt64(rvalue, BigInt(r), true);
	else if (rt === 'j') rdv.setBigInt64(rvalue, r, true);
	else if (rt === 'f') rdv.setFloat32(rvalue, r, true);
	else rdv.setFloat64(rvalue, r, true);
});

// wffi_scalar_of returns the only element of a single scalar field struct, which the wasm C ABI
// passes and returns like that scalar, or `NULL`.
static wffi_type *wffi_scalar_of(wffi_type *t) {
	if (t->type != WFFI_STRUCT || t->elements == NULL) {
		return NULL;
	}
	wffi_type **el = t->elements;
	if (el[0] == NULL || el[1] != NULL) {
		return NULL;
	}
	wffi_type *e = el[0];
	return e->type == WFFI_STRUCT ? wffi_scalar_of(e) : e;
}

// wffi_read_arg reads the argument value at `p` of type `t` into `slot`, returns its kind.
static uint8_t wffi_read_arg(wffi_type *t, void *p, void *slot) {
	int64_t *iv = (int64_t *)slot;
	double *dv = (double *)slot;
	switch (t->type) {
	case WFFI_FLOAT: *dv = *(float *)p; return WK_FLOAT;
	case WFFI_DOUBLE: *dv = *(double *)p; return WK_DOUBLE;
	case WFFI_UINT8: *iv = *(uint8_t *)p; return WK_INT;
	case WFFI_SINT8: *iv = *(int8_t *)p; return WK_INT;
	case WFFI_UINT16: *iv = *(uint16_t *)p; return WK_INT;
	case WFFI_SINT16: *iv = *(int16_t *)p; return WK_INT;
	case WFFI_UINT32: *iv = *(uint32_t *)p; return WK_INT;
	case WFFI_SINT32: *iv = *(int32_t *)p; return WK_INT;
	case WFFI_UINT64:
	case WFFI_SINT64: *iv = *(int64_t *)p; return WK_INT;
	case WFFI_POINTER: *iv = (int64_t)(uint32_t)*(uint64_t *)p; return WK_INT; // an 8 byte argument slot
	case WFFI_STRUCT: {
		wffi_type *s = wffi_scalar_of(t);
		if (s != NULL) {
			return wffi_read_arg(s, p, slot);
		}
		*iv = (int64_t)(uintptr_t)p; // passed indirectly
		return WK_INT;
	}
	default: *iv = 0; return WK_INT;
	}
}

void ffi_call(void *cif, void *fn, void *rvalue, void *avalue) {
	wffi_cif *c = (wffi_cif *)cif;
	void **values = (void **)avalue;
	uint8_t kinds[32];
	int64_t slots[32];
	if (c->nargs > 32) {
		fprintf(stderr, "W FFI: more than 32 arguments are not supported\n");
		abort();
	}
	for (unsigned i = 0; i < c->nargs; i++) {
		kinds[i] = wffi_read_arg(c->atypes[i], values[i], &slots[i]);
	}
	wffi_type *rt = c->rtype;
	int sret = rt != NULL && rt->type == WFFI_STRUCT && wffi_scalar_of(rt) == NULL;
	if (rt != NULL && rt->type == WFFI_STRUCT && !sret) {
		// a single scalar struct comes back like the scalar, the struct is that scalar's bytes
		int64_t r = 0;
		wffi_js_call(fn, (int)c->nargs, kinds, slots, &r, 0);
		memcpy(rvalue, &r, (size_t)wffi_scalar_of(rt)->size);
		return;
	}
	wffi_js_call(fn, (int)c->nargs, kinds, slots, rvalue, sret);
	if (rvalue != NULL && rt != NULL && rt->type == WFFI_POINTER) {
		*(uint64_t *)rvalue = (uint32_t)*(uint64_t *)rvalue; // zero extend the 32-bit address
	}
}

// ffi_closure_alloc returns `NULL`: the browser can not make executable closures.
void *ffi_closure_alloc(unsigned long size, void **code) {
	(void)size;
	*code = NULL;
	return NULL;
}

void ffi_closure_free(void *closure) {
	(void)closure;
}

// ffi_prep_closure_loc always fails, there is no closure to prepare.
int ffi_prep_closure_loc(void *closure, void *cif, void *fun, void *user_data, void *codeloc) {
	(void)closure;
	(void)cif;
	(void)fun;
	(void)user_data;
	(void)codeloc;
	return 1;
}

// ---------------------------------------------------------------------------------------------
// dlopen / dlsym

// c_wasm_lib_handle is the one "library" every system library the browser build knows maps to.
#define c_wasm_lib_handle ((void *)1)

static const char *wasm_dl_error = NULL;
static char wasm_dl_error_buf[256];

// Non variadic wrappers: a variadic C fn takes its variadic part as one pointer in wasm.
static int wasm_open(const char *path, int flags, unsigned mode) { return open(path, flags, mode); }
static int wasm_fcntl(int fd, int cmd, long arg) { return fcntl(fd, cmd, arg); }
static int wasm_ioctl(int fd, unsigned long req, void *arg) { return ioctl(fd, req, arg); }

typedef struct {
	const char *name;
	void *addr;
} wasm_sym;

#define S(ident) {#ident, (void *)&ident}
static const wasm_sym wasm_syms[] = {
	{"open", (void *)&wasm_open},
	{"fcntl", (void *)&wasm_fcntl},
	{"ioctl", (void *)&wasm_ioctl},
	{"ffi_type_void", &wffi_type_void},
	{"ffi_type_uint8", &wffi_type_uint8},
	{"ffi_type_sint8", &wffi_type_sint8},
	{"ffi_type_uint16", &wffi_type_uint16},
	{"ffi_type_sint16", &wffi_type_sint16},
	{"ffi_type_uint32", &wffi_type_uint32},
	{"ffi_type_sint32", &wffi_type_sint32},
	{"ffi_type_uint64", &wffi_type_uint64},
	{"ffi_type_sint64", &wffi_type_sint64},
	{"ffi_type_float", &wffi_type_float},
	{"ffi_type_double", &wffi_type_double},
	{"ffi_type_pointer", &wffi_type_pointer},
	S(__errno_location),
	S(stdout),
	S(stderr),
	S(stdin),
	S(optind),
	S(tzname),
	S(abort), S(abs), S(accept), S(access), S(acos), S(asin), S(atan), S(atan2), S(atan2f), S(atexit),
	S(atof), S(atoi), S(atol), S(bind), S(bsearch), S(calloc), S(cbrt), S(ceil), S(ceilf), S(chmod),
	S(clock), S(clock_gettime), S(close), S(closedir), S(connect), S(cos), S(cosf), S(cosh),
	S(difftime), S(exit), S(exp), S(exp2), S(expf), S(expm1), S(fabs), S(fabsf), S(fclose), S(feof),
	S(ferror), S(fflush), S(fgetc), S(fgets), S(fileno), S(floor), S(floorf), S(fmax), S(fmaxf),
	S(fmin), S(fminf), S(fmod), S(fmodf), S(fopen), S(fputc), S(fputs), S(fread), S(free),
	S(freeaddrinfo), S(frexp), S(fseeko), S(fsync), S(ftello), S(ftruncate), S(fwrite),
	S(gai_strerror), S(getaddrinfo), S(getchar), S(getcwd), S(getenv), S(getpid), S(getppid),
	S(getsockname), S(gettimeofday), S(getuid), S(gmtime), S(hypot), S(isalnum), S(isalpha),
	S(isatty), S(isdigit), S(isspace), S(kill), S(labs), S(ldexp), S(listen), S(localtime), S(log),
	S(log10), S(log1p), S(log2), S(logf), S(lseek), S(lstat), S(malloc), S(memchr), S(memcmp),
	S(memcpy), S(memmove), S(memset), S(mkdir), S(mktime), S(modf), S(nanosleep), S(opendir),
	S(pclose), S(popen), S(posix_memalign), S(pow), S(powf), S(pthread_create), S(pthread_detach),
	S(pthread_join), S(pthread_mutex_destroy), S(pthread_mutex_init), S(pthread_mutex_lock),
	S(pthread_mutex_trylock), S(pthread_mutex_unlock), S(pthread_rwlock_destroy),
	S(pthread_rwlock_init), S(pthread_rwlock_rdlock), S(pthread_rwlock_tryrdlock),
	S(pthread_rwlock_trywrlock), S(pthread_rwlock_unlock), S(pthread_rwlock_wrlock), S(pthread_self),
	S(putchar), S(puts), S(qsort), S(raise), S(rand), S(read), S(readdir), S(readlink), S(realloc),
	S(realpath), S(recv), S(recvfrom), S(remove), S(rename), S(rewind), S(rmdir), S(round), S(roundf),
	S(sched_yield), S(send), S(sendto), S(setenv), S(setsockopt), S(sin), S(sinf), S(sinh), S(sleep),
	S(socket), S(sqrt), S(sqrtf), S(srand), S(stat), S(strcat), S(strchr), S(strcmp), S(strcpy),
	S(strdup), S(strerror), S(strftime), S(strlen), S(strncmp), S(strncpy), S(strrchr), S(strstr),
	S(strtod), S(strtol), S(strtoul), S(sysconf), S(system), S(tan), S(tanf), S(tanh), S(tcgetattr),
	S(tcsetattr), S(time), S(tolower), S(toupper), S(trunc), S(tzset), S(ungetc), S(unlink),
	S(unsetenv), S(usleep), S(write), S(writev),
};
#undef S

// wasm_known_lib returns `1` if the file name of `path` names a library of `wasm_syms`.
static int wasm_known_lib(const char *path) {
	const char *base = strrchr(path, '/');
	base = base ? base + 1 : path;
	static const char *libs[] = {"libc.", "libm.", "libffi.", "libdl.", "libpthread.", "ucrtbase.", "msvcrt."};
	for (size_t i = 0; i < sizeof(libs) / sizeof(libs[0]); i++) {
		if (strncmp(base, libs[i], strlen(libs[i])) == 0) {
			return 1;
		}
	}
	return 0;
}

void *wasm_dlopen(const char *path, int flags) {
	(void)flags;
	if (path == NULL || wasm_known_lib(path)) {
		return c_wasm_lib_handle;
	}
	snprintf(wasm_dl_error_buf, sizeof(wasm_dl_error_buf), "%s: shared libraries are not available in the browser", path);
	wasm_dl_error = wasm_dl_error_buf;
	return NULL;
}

void *wasm_dlsym(void *handle, const char *name) {
	(void)handle;
	for (size_t i = 0; i < sizeof(wasm_syms) / sizeof(wasm_syms[0]); i++) {
		if (strcmp(wasm_syms[i].name, name) == 0) {
			return wasm_syms[i].addr;
		}
	}
	snprintf(wasm_dl_error_buf, sizeof(wasm_dl_error_buf), "%s: symbol not available in the browser build", name);
	wasm_dl_error = wasm_dl_error_buf;
	return NULL;
}

int wasm_dlclose(void *handle) {
	(void)handle;
	return 0;
}

char *wasm_dlerror(void) {
	const char *e = wasm_dl_error;
	wasm_dl_error = NULL;
	return (char *)e;
}
