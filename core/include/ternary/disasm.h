#ifndef TERNARY_DISASM_H
#define TERNARY_DISASM_H

#include <stddef.h>
#include <stdint.h>

int tc_register_name(int64_t field, char *out);
int tc_disassemble(int64_t word, int64_t immediate_word, int has_immediate_word, char *out, size_t capacity);

#endif
