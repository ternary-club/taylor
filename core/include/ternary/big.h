#ifndef TERNARY_BIG_H
#define TERNARY_BIG_H

#include <stdbool.h>
#include <stdint.h>

#define TC_BIG_LIMBS 10

typedef struct {
    uint32_t limb[TC_BIG_LIMBS];
} tc_big;

tc_big tc_big_from_i64(int64_t value);
bool tc_big_fits_i64(tc_big value);
int64_t tc_big_to_i64(tc_big value);

tc_big tc_big_add(tc_big a, tc_big b);
tc_big tc_big_sub(tc_big a, tc_big b);
tc_big tc_big_neg(tc_big a);
tc_big tc_big_mul(tc_big a, tc_big b);
void tc_big_divmod(tc_big a, tc_big b, tc_big *quotient, tc_big *remainder);

int tc_big_sign(tc_big a);
int tc_big_cmp(tc_big a, tc_big b);
bool tc_big_eq(tc_big a, tc_big b);
bool tc_big_is_zero(tc_big a);

tc_big tc_big_pow3(int exponent);
tc_big tc_big_half(int trits);
tc_big tc_big_wrap(tc_big value, int trits);
bool tc_big_in_range(tc_big value, int trits);

int tc_big_to_digits(tc_big value, int8_t *digits, int count);
tc_big tc_big_from_digits(const int8_t *digits, int count);

#endif
