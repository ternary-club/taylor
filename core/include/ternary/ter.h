#ifndef TERNARY_TER_H
#define TERNARY_TER_H

#include <stddef.h>
#include <stdint.h>

#include "ternary/machine.h"

#define TC_TER_FORMAT_MAJOR 1
#define TC_TER_FORMAT_MINOR 0
#define TC_ISA_MAJOR 1
#define TC_ISA_MINOR 0

typedef enum { TC_SEG_LOAD = 1, TC_SEG_SYMBOLS = 2, TC_SEG_SOURCE_MAP = 3 } tc_segment_kind;

typedef struct {
    tc_segment_kind kind;
    int64_t address;
    int64_t trytes;
    int16_t *data;
    char *text;
    size_t text_length;
} tc_segment;

typedef struct {
    int format_major, format_minor, isa_major, isa_minor;
    int64_t entry;
    size_t count;
    tc_segment *segments;
} tc_program;

typedef enum {
    TC_TER_OK = 0,
    TC_TER_TRUNCATED,
    TC_TER_BAD_MAGIC,
    TC_TER_BAD_CRC,
    TC_TER_NEWER_VERSION,
    TC_TER_NO_MEMORY,
    TC_TER_DOES_NOT_FIT
} tc_ter_status;

uint32_t tc_crc32(const uint8_t *data, size_t length);
tc_ter_status tc_ter_decode(const uint8_t *bytes, size_t length, tc_program *program);
uint8_t *tc_ter_encode(const tc_program *program, size_t *length);
void tc_program_free(tc_program *program);
tc_ter_status tc_program_load(const tc_program *program, tc_machine *machine);
const char *tc_ter_status_text(tc_ter_status status);

#endif
