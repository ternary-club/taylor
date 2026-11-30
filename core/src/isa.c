#include "ternary/isa.h"

#include <string.h>

const tc_instr_info *tc_isa_by_opcode(int opcode) {
    for (int i = 0; i < tc_isa_count; i++)
        if (tc_isa[i].opcode == opcode) return &tc_isa[i];
    return 0;
}

const tc_instr_info *tc_isa_by_mnemonic(const char *mnemonic) {
    for (int i = 0; i < tc_isa_count; i++)
        if (strcmp(tc_isa[i].mnemonic, mnemonic) == 0) return &tc_isa[i];
    return 0;
}

int tc_format_uses_immediate(tc_format format) {
    switch (format) {
        case TC_FMT_RI:
        case TC_FMT_RS:
        case TC_FMT_M:
        case TC_FMT_J:
        case TC_FMT_BT:
        case TC_FMT_B3:
        case TC_FMT_S:
            return 1;
        default:
            return 0;
    }
}
