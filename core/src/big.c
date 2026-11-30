#include "ternary/big.h"

#include <string.h>

#define BITS (TC_BIG_LIMBS * 32)

static tc_big zero(void) {
    tc_big z;
    memset(&z, 0, sizeof z);
    return z;
}

tc_big tc_big_from_i64(int64_t value) {
    tc_big r;
    uint64_t u = (uint64_t)value;
    uint32_t fill = value < 0 ? 0xffffffffu : 0;
    r.limb[0] = (uint32_t)u;
    r.limb[1] = (uint32_t)(u >> 32);
    for (int i = 2; i < TC_BIG_LIMBS; i++) r.limb[i] = fill;
    return r;
}

bool tc_big_fits_i64(tc_big value) {
    uint32_t fill = (value.limb[1] & 0x80000000u) ? 0xffffffffu : 0;
    for (int i = 2; i < TC_BIG_LIMBS; i++)
        if (value.limb[i] != fill) return false;
    return true;
}

int64_t tc_big_to_i64(tc_big value) {
    return (int64_t)(((uint64_t)value.limb[1] << 32) | value.limb[0]);
}

tc_big tc_big_add(tc_big a, tc_big b) {
    tc_big r;
    uint64_t carry = 0;
    for (int i = 0; i < TC_BIG_LIMBS; i++) {
        uint64_t s = (uint64_t)a.limb[i] + b.limb[i] + carry;
        r.limb[i] = (uint32_t)s;
        carry = s >> 32;
    }
    return r;
}

tc_big tc_big_neg(tc_big a) {
    tc_big r;
    for (int i = 0; i < TC_BIG_LIMBS; i++) r.limb[i] = ~a.limb[i];
    return tc_big_add(r, tc_big_from_i64(1));
}

tc_big tc_big_sub(tc_big a, tc_big b) { return tc_big_add(a, tc_big_neg(b)); }

int tc_big_sign(tc_big a) {
    if (a.limb[TC_BIG_LIMBS - 1] & 0x80000000u) return -1;
    return tc_big_is_zero(a) ? 0 : 1;
}

bool tc_big_is_zero(tc_big a) {
    for (int i = 0; i < TC_BIG_LIMBS; i++)
        if (a.limb[i]) return false;
    return true;
}

bool tc_big_eq(tc_big a, tc_big b) { return memcmp(&a, &b, sizeof a) == 0; }

int tc_big_cmp(tc_big a, tc_big b) { return tc_big_sign(tc_big_sub(a, b)); }

static tc_big magnitude(tc_big a) { return tc_big_sign(a) < 0 ? tc_big_neg(a) : a; }

static tc_big mul_unsigned(tc_big a, tc_big b) {
    uint32_t out[TC_BIG_LIMBS] = {0};
    for (int i = 0; i < TC_BIG_LIMBS; i++) {
        uint64_t carry = 0;
        if (!a.limb[i]) continue;
        for (int j = 0; i + j < TC_BIG_LIMBS; j++) {
            uint64_t t = (uint64_t)a.limb[i] * b.limb[j] + out[i + j] + carry;
            out[i + j] = (uint32_t)t;
            carry = t >> 32;
        }
    }
    tc_big r;
    memcpy(r.limb, out, sizeof out);
    return r;
}

tc_big tc_big_mul(tc_big a, tc_big b) {
    int negative = (tc_big_sign(a) < 0) != (tc_big_sign(b) < 0);
    tc_big r = mul_unsigned(magnitude(a), magnitude(b));
    return negative ? tc_big_neg(r) : r;
}

static int bit(tc_big a, int i) { return (a.limb[i / 32] >> (i % 32)) & 1; }

static tc_big shl1(tc_big a, int in) {
    tc_big r;
    uint32_t carry = (uint32_t)in;
    for (int i = 0; i < TC_BIG_LIMBS; i++) {
        r.limb[i] = (a.limb[i] << 1) | carry;
        carry = a.limb[i] >> 31;
    }
    return r;
}

static bool fits_native_division(tc_big a, tc_big b) {
    return tc_big_fits_i64(a) && tc_big_fits_i64(b) && tc_big_to_i64(a) != INT64_MIN && !tc_big_is_zero(b);
}

static bool fits_one_limb(tc_big a) {
    for (int i = 1; i < TC_BIG_LIMBS; i++)
        if (a.limb[i]) return false;
    return a.limb[0] != 0;
}

static void divmod_by_limb(tc_big n, uint32_t d, tc_big *q, tc_big *r) {
    uint64_t rest = 0;
    *q = zero();
    for (int i = TC_BIG_LIMBS - 1; i >= 0; i--) {
        uint64_t part = (rest << 32) | n.limb[i];
        q->limb[i] = (uint32_t)(part / d);
        rest = part % d;
    }
    *r = tc_big_from_i64((int64_t)rest);
}

static void divmod_by_bits(tc_big n, tc_big d, tc_big *q, tc_big *r) {
    *q = zero();
    *r = zero();
    for (int i = BITS - 1; i >= 0; i--) {
        *r = shl1(*r, bit(n, i));
        *q = shl1(*q, 0);
        if (tc_big_cmp(*r, d) >= 0) {
            *r = tc_big_sub(*r, d);
            q->limb[0] |= 1;
        }
    }
}

void tc_big_divmod(tc_big a, tc_big b, tc_big *quotient, tc_big *remainder) {
    if (fits_native_division(a, b)) {
        int64_t x = tc_big_to_i64(a), y = tc_big_to_i64(b);
        if (quotient) *quotient = tc_big_from_i64(x / y);
        if (remainder) *remainder = tc_big_from_i64(x % y);
        return;
    }
    int qneg = (tc_big_sign(a) < 0) != (tc_big_sign(b) < 0);
    int rneg = tc_big_sign(a) < 0;
    tc_big n = magnitude(a), d = magnitude(b), q, r;
    if (fits_one_limb(d))
        divmod_by_limb(n, d.limb[0], &q, &r);
    else
        divmod_by_bits(n, d, &q, &r);
    if (quotient) *quotient = qneg ? tc_big_neg(q) : q;
    if (remainder) *remainder = rneg ? tc_big_neg(r) : r;
}

tc_big tc_big_pow3(int exponent) {
    static tc_big table[163];
    static int ready = 0;
    if (!ready) {
        table[0] = tc_big_from_i64(1);
        for (int i = 1; i < 163; i++) table[i] = tc_big_mul(table[i - 1], tc_big_from_i64(3));
        ready = 1;
    }
    return table[exponent];
}

tc_big tc_big_half(int trits) {
    tc_big q;
    tc_big_divmod(tc_big_sub(tc_big_pow3(trits), tc_big_from_i64(1)), tc_big_from_i64(2), &q, 0);
    return q;
}

tc_big tc_big_wrap(tc_big value, int trits) {
    tc_big h = tc_big_half(trits), m = tc_big_pow3(trits), r;
    tc_big_divmod(tc_big_add(value, h), m, 0, &r);
    if (tc_big_sign(r) < 0) r = tc_big_add(r, m);
    return tc_big_sub(r, h);
}

bool tc_big_in_range(tc_big value, int trits) {
    tc_big h = tc_big_half(trits);
    return tc_big_cmp(value, h) <= 0 && tc_big_cmp(value, tc_big_neg(h)) >= 0;
}

int tc_big_to_digits(tc_big value, int8_t *digits, int count) {
    tc_big three = tc_big_from_i64(3);
    for (int i = 0; i < count; i++) {
        tc_big q, r;
        tc_big_divmod(value, three, &q, &r);
        int d = (int)tc_big_to_i64(r);
        if (d == 2) d = -1;
        if (d == -2) d = 1;
        digits[i] = (int8_t)d;
        tc_big_divmod(tc_big_sub(value, tc_big_from_i64(d)), three, &value, 0);
    }
    return tc_big_is_zero(value);
}

tc_big tc_big_from_digits(const int8_t *digits, int count) {
    tc_big r = zero();
    for (int i = count - 1; i >= 0; i--)
        r = tc_big_add(tc_big_mul(r, tc_big_from_i64(3)), tc_big_from_i64(digits[i]));
    return r;
}
