#ifndef TERNARY_MACHINE_H
#define TERNARY_MACHINE_H

#include <stddef.h>
#include <stdint.h>

#include "ternary/isa.h"

#define TC_INVALID_TRYTE INT16_MIN
#define TC_DEFAULT_MEMORY INT64_C(14348907)

typedef enum { TC_RUNNING, TC_EXITED, TC_FAULTED } tc_mode;

typedef struct {
    int64_t service;
    int64_t a, b, c;
    int64_t result, error;
} tc_event;

typedef struct {
    void *ctx;
    void (*event)(void *ctx, const tc_event *event);
    int (*read_char)(void *ctx, int64_t *code_point);
    int (*read_int)(void *ctx, int64_t *value);
    void (*write_text)(void *ctx, const char *text, size_t length);
    int64_t (*open)(void *ctx, const char *path, int mode);
    int64_t (*read)(void *ctx, int64_t handle, uint8_t *buffer, int64_t count);
    int64_t (*write)(void *ctx, int64_t handle, const uint8_t *buffer, int64_t count);
    int64_t (*close)(void *ctx, int64_t handle);
} tc_host;

typedef struct {
    int64_t regs[9];
    int64_t ip, sp;
    int s, c, v;
    tc_mode mode;
    tc_fault fault;
    int64_t exit_status;
    int64_t steps, budget;
    int64_t size, limit;
    int16_t *mem;
    tc_host host;
} tc_machine;

typedef struct {
    int row;
    int view;
} tc_reg;

int tc_machine_init(tc_machine *m, int64_t memory_trytes, int64_t budget);
void tc_machine_free(tc_machine *m);
void tc_machine_step(tc_machine *m);
void tc_machine_run(tc_machine *m);
void tc_host_call(tc_machine *m, int64_t service, int64_t next);

int64_t tc_mem_read(const tc_machine *m, int64_t address, int trytes, int *bad);
void tc_mem_write(tc_machine *m, int64_t address, int trytes, int64_t value);

int tc_view_trits(int view);
tc_reg tc_decode_reg(int64_t field, int *legal);

size_t tc_render_int(int64_t value, int format, char *out);

#endif
