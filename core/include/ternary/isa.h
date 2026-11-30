#ifndef TERNARY_ISA_H
#define TERNARY_ISA_H

#include <stdint.h>

#include "ternary/isa_ops.h"

typedef struct {
    int opcode;
    const char *mnemonic;
    tc_format format;
    int table_arity;
    int8_t table2[3][3];
    int8_t table1[3];
} tc_instr_info;

extern const tc_instr_info tc_isa[];
extern const int tc_isa_count;
extern const char *const tc_fault_names[];
extern const char *const tc_service_names[];
extern const int tc_service_count;

const tc_instr_info *tc_isa_by_opcode(int opcode);
const tc_instr_info *tc_isa_by_mnemonic(const char *mnemonic);
int tc_format_uses_immediate(tc_format format);

#endif
