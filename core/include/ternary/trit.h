#ifndef TERNARY_TRIT_H
#define TERNARY_TRIT_H

#include <stdint.h>

#include "ternary/big.h"

#define TC_TRYTE 9
#define TC_WORD 27
#define TC_TRIPLE 81
#define TC_TRYTE_HALF 9841
#define TC_WORD_HALF INT64_C(3812798742493)

int64_t tc_pow3(int exponent);
int64_t tc_wrap(int64_t value, int trits);
int tc_digit(int64_t value, int index);
int64_t tc_field(int64_t value, int first, int count);
int tc_sign(int64_t value);

tc_big tc_wrap_big(tc_big value, int trits);
tc_big tc_overflow_part(tc_big exact, tc_big wrapped, int trits);

#endif
