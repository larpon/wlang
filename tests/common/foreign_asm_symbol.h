#ifdef __APPLE__
#define FOREIGN_ASM_SYMBOL "_w$negate"
#else
#define FOREIGN_ASM_SYMBOL "w$negate"
#endif
long foreign_asm_symbol_negate(long n) __asm__(FOREIGN_ASM_SYMBOL);
long foreign_asm_symbol_negate(long n) { return -n; }
