// test C function and function like macro with same name. See `tests/common/foreign_no_macro_test.w`
static long no_macro_negate(long n) { return -n; }
#define no_macro_negate(n) not_a_function_call n
