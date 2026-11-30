#include "ternary/disasm.h"

#include <stdio.h>

#include "ternary/isa.h"
#include "ternary/machine.h"
#include "ternary/trit.h"

static const char *const RELATIONS[3][3] = {{">=", "!=", "<="}, {"?", "?", "?"}, {"<", "=", ">"}};

int tc_register_name(int64_t field, char *out) {
    int legal;
    tc_reg r = tc_decode_reg(field, &legal);
    if (!legal || r.view == 0) return 0;
    static const char widths[] = {0, '1', '2', '3', '9'};
    char row = (char)('a' + (r.view == 4 ? r.row / 3 : r.row));
    out[0] = widths[r.view];
    out[1] = row;
    out[2] = 0;
    return 1;
}

int tc_disassemble(int64_t word, int64_t immediate_word, int has_immediate_word, char *out, size_t capacity) {
    int op = (int)tc_field(word, 0, 4);
    int64_t fa = tc_field(word, 4, 4), fb = tc_field(word, 8, 4), imm = tc_field(word, 13, 14);
    int long_flag = tc_digit(word, 12);
    const tc_instr_info *info = tc_isa_by_opcode(op);
    if (!info) {
        snprintf(out, capacity, ".word %lld", (long long)word);
        return 1;
    }
    int uses_long = tc_format_uses_immediate(info->format) && long_flag == 1;
    if (uses_long) {
        if (!has_immediate_word) {
            snprintf(out, capacity, ".word %lld", (long long)word);
            return 1;
        }
        imm = immediate_word;
    }
    char a[4] = "", b[4] = "";
    tc_register_name(fa, a);
    tc_register_name(fb, b);
    int words = uses_long ? 2 : 1;
    switch (info->format) {
        case TC_FMT_N:
            snprintf(out, capacity, "%s", info->mnemonic);
            break;
        case TC_FMT_R:
            snprintf(out, capacity, "%s %s", info->mnemonic, a);
            break;
        case TC_FMT_RR:
            snprintf(out, capacity, "%s %s, %s", info->mnemonic, a, b);
            break;
        case TC_FMT_RI:
        case TC_FMT_RS:
            snprintf(out, capacity, "%s %s, %lld", info->mnemonic, a, (long long)imm);
            break;
        case TC_FMT_M:
            if (b[0])
                snprintf(out, capacity, "%s %s, [%s %+lld]", info->mnemonic, a, b, (long long)imm);
            else
                snprintf(out, capacity, "%s %s, [%lld]", info->mnemonic, a, (long long)imm);
            break;
        case TC_FMT_J:
            snprintf(out, capacity, "%s %+lld", info->mnemonic, (long long)imm);
            break;
        case TC_FMT_BT: {
            int cond = tc_digit(fa, 0), pol = tc_digit(fa, 1);
            snprintf(out, capacity, "%s %s, %+lld", info->mnemonic, RELATIONS[pol + 1][cond + 1], (long long)imm);
            break;
        }
        case TC_FMT_B3:
            snprintf(out, capacity, "%s %+lld, %+lld, %+lld", info->mnemonic, (long long)tc_field(imm, 0, 9),
                     (long long)tc_field(imm, 9, 9), (long long)tc_field(imm, 18, 9));
            break;
        case TC_FMT_S:
            snprintf(out, capacity, "%s %lld", info->mnemonic, (long long)imm);
            break;
    }
    return words;
}
