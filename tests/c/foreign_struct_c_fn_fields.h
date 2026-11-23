// C fn table for `tests/c/foreign_struct_c_fn_fields.w`
#include <stdint.h>

struct W_MathTable {
	int32_t (*add)(int32_t, int32_t);
	double (*half)(double);
	void (*store)(int32_t*, int32_t);
};

static int32_t w_math_add(int32_t a, int32_t b) { return a + b; }
static double w_math_half(double x) { return x / 2.0; }
static void w_math_store(int32_t* dst, int32_t value) { *dst = value; }

static struct W_MathTable w_math_table = { w_math_add, w_math_half, w_math_store };

static struct W_MathTable* w_math_table_get(void) { return &w_math_table; }
