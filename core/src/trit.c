#include "ternary/trit.h"

int64_t tc_pow3(int exponent) {
    int64_t r = 1;
    for (int i = 0; i < exponent; i++) r *= 3;
    return r;
}

static int fits_fast(int trits) { return trits <= 38; }

int64_t tc_wrap(int64_t value, int trits) {
    int64_t m = tc_pow3(trits), h = (m - 1) / 2;
    int64_t r = (value % m + m) % m;
    if (r > h) r -= m;
    return r;
}

int tc_digit(int64_t value, int index) {
    for (int i = 0; i < index; i++) value = (value - tc_wrap(value, 1)) / 3;
    return (int)tc_wrap(value, 1);
}

int64_t tc_field(int64_t value, int first, int count) {
    int64_t r = 0, p = 1;
    for (int i = 0; i < first; i++) value = (value - tc_wrap(value, 1)) / 3;
    for (int i = 0; i < count; i++) {
        int d = (int)tc_wrap(value, 1);
        r += d * p;
        p *= 3;
        value = (value - d) / 3;
    }
    return r;
}

int tc_sign(int64_t value) { return (value > 0) - (value < 0); }

tc_big tc_wrap_big(tc_big value, int trits) {
    if (fits_fast(trits) && tc_big_fits_i64(value)) {
        int64_t v = tc_big_to_i64(value);
        if (v > -INT64_C(4000000000000000000) && v < INT64_C(4000000000000000000))
            return tc_big_from_i64(tc_wrap(v, trits));
    }
    return tc_big_wrap(value, trits);
}

tc_big tc_overflow_part(tc_big exact, tc_big wrapped, int trits) {
    tc_big diff = tc_big_sub(exact, wrapped);
    if (tc_big_is_zero(diff)) return diff;
    if (fits_fast(trits) && tc_big_fits_i64(diff)) return tc_big_from_i64(tc_big_to_i64(diff) / tc_pow3(trits));
    tc_big q;
    tc_big_divmod(diff, tc_big_pow3(trits), &q, 0);
    return q;
}
