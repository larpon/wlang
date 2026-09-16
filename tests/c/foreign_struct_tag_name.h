// C test types for `tests/c/foreign_struct_tag_name.w`
struct W_TagOnly {
	int a;
	int b;
};

union W_TagUnion {
	int i;
	float f;
};

typedef struct {
	int x;
} W_TypedefOnly;
