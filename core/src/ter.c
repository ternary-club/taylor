#include "ternary/ter.h"

#include <stdlib.h>
#include <string.h>

#include "ternary/trit.h"

#define HEADER_BYTES 20
#define ENTRY_BYTES 32

uint32_t tc_crc32(const uint8_t *data, size_t length) {
    uint32_t crc = 0xffffffffu;
    for (size_t i = 0; i < length; i++) {
        crc ^= data[i];
        for (int k = 0; k < 8; k++) crc = (crc >> 1) ^ (0xedb88320u & (0u - (crc & 1)));
    }
    return ~crc;
}

static uint64_t get_u(const uint8_t *p, int n) {
    uint64_t v = 0;
    for (int i = n - 1; i >= 0; i--) v = (v << 8) | p[i];
    return v;
}

static void put_u(uint8_t *p, uint64_t v, int n) {
    for (int i = 0; i < n; i++) p[i] = (uint8_t)(v >> (8 * i));
}

static size_t payload_bytes(int64_t trytes) { return (size_t)((trytes * TC_TRYTE + 3) / 4); }

static int get_trit(const uint8_t *payload, int64_t index) { return (payload[index / 4] >> (2 * (index % 4))) & 3; }

static void unpack(const uint8_t *payload, int64_t trytes, int16_t *out) {
    for (int64_t t = 0; t < trytes; t++) {
        int value = 0, invalid = 0;
        for (int i = TC_TRYTE - 1; i >= 0; i--) {
            int code = get_trit(payload, t * TC_TRYTE + i);
            if (code == 3) invalid = 1;
            value = value * 3 + (code - 1);
        }
        out[t] = invalid ? TC_INVALID_TRYTE : (int16_t)value;
    }
}

static void pack(const int16_t *trytes, int64_t count, uint8_t *payload) {
    size_t bytes = payload_bytes(count);
    memset(payload, 0x55, bytes);
    for (int64_t t = 0; t < count; t++) {
        int64_t value = trytes[t];
        for (int i = 0; i < TC_TRYTE; i++) {
            int64_t index = t * TC_TRYTE + i;
            int code = trytes[t] == TC_INVALID_TRYTE ? 3 : tc_digit(value, i) + 1;
            uint8_t *b = &payload[index / 4];
            int shift = 2 * (int)(index % 4);
            *b = (uint8_t)((*b & ~(3 << shift)) | (code << shift));
        }
    }
}

void tc_program_free(tc_program *program) {
    for (size_t i = 0; i < program->count; i++) {
        free(program->segments[i].data);
        free(program->segments[i].text);
    }
    free(program->segments);
    memset(program, 0, sizeof *program);
}

static tc_ter_status decode(const uint8_t *bytes, size_t length, tc_program *program) {
    if (length < HEADER_BYTES + 4) return TC_TER_TRUNCATED;
    if (memcmp(bytes, "TERN", 4) != 0) return TC_TER_BAD_MAGIC;
    if (tc_crc32(bytes, length - 4) != (uint32_t)get_u(bytes + length - 4, 4)) return TC_TER_BAD_CRC;
    program->format_major = bytes[4];
    program->format_minor = bytes[5];
    program->isa_major = bytes[6];
    program->isa_minor = bytes[7];
    if (program->format_major > TC_TER_FORMAT_MAJOR || program->isa_major > TC_ISA_MAJOR) return TC_TER_NEWER_VERSION;
    program->entry = (int64_t)get_u(bytes + 8, 8);
    uint64_t count = get_u(bytes + 16, 4);
    size_t body = length - 4;
    if (count > (body - HEADER_BYTES) / ENTRY_BYTES) return TC_TER_TRUNCATED;
    program->segments = calloc(count ? count : 1, sizeof *program->segments);
    if (!program->segments) return TC_TER_NO_MEMORY;
    program->count = count;
    size_t offset = HEADER_BYTES + count * ENTRY_BYTES;
    for (uint64_t i = 0; i < count; i++) {
        const uint8_t *e = bytes + HEADER_BYTES + i * ENTRY_BYTES;
        tc_segment *s = &program->segments[i];
        s->kind = (tc_segment_kind)e[0];
        s->address = (int64_t)get_u(e + 8, 8);
        s->trytes = (int64_t)get_u(e + 16, 8);
        uint64_t size = get_u(e + 24, 8);
        if (size > body - offset) return TC_TER_TRUNCATED;
        if (s->kind == TC_SEG_LOAD) {
            if (s->trytes < 0 || (uint64_t)s->trytes > size * 4 / TC_TRYTE + 1 || payload_bytes(s->trytes) != size)
                return TC_TER_TRUNCATED;
            s->data = malloc((size_t)(s->trytes ? s->trytes : 1) * sizeof *s->data);
            if (!s->data) return TC_TER_NO_MEMORY;
            unpack(bytes + offset, s->trytes, s->data);
        } else {
            s->text = malloc(size + 1);
            if (!s->text) return TC_TER_NO_MEMORY;
            memcpy(s->text, bytes + offset, size);
            s->text[size] = 0;
            s->text_length = size;
        }
        offset += size;
    }
    return offset == body ? TC_TER_OK : TC_TER_TRUNCATED;
}

tc_ter_status tc_ter_decode(const uint8_t *bytes, size_t length, tc_program *program) {
    memset(program, 0, sizeof *program);
    tc_ter_status status = decode(bytes, length, program);
    if (status != TC_TER_OK) tc_program_free(program);
    return status;
}

uint8_t *tc_ter_encode(const tc_program *program, size_t *length) {
    size_t total = HEADER_BYTES + program->count * ENTRY_BYTES + 4;
    for (size_t i = 0; i < program->count; i++) {
        const tc_segment *s = &program->segments[i];
        total += s->kind == TC_SEG_LOAD ? payload_bytes(s->trytes) : s->text_length;
    }
    uint8_t *out = calloc(total, 1);
    if (!out) return 0;
    memcpy(out, "TERN", 4);
    out[4] = TC_TER_FORMAT_MAJOR;
    out[5] = TC_TER_FORMAT_MINOR;
    out[6] = TC_ISA_MAJOR;
    out[7] = TC_ISA_MINOR;
    put_u(out + 8, (uint64_t)program->entry, 8);
    put_u(out + 16, program->count, 4);
    size_t offset = HEADER_BYTES + program->count * ENTRY_BYTES;
    for (size_t i = 0; i < program->count; i++) {
        const tc_segment *s = &program->segments[i];
        uint8_t *e = out + HEADER_BYTES + i * ENTRY_BYTES;
        size_t size = s->kind == TC_SEG_LOAD ? payload_bytes(s->trytes) : s->text_length;
        e[0] = (uint8_t)s->kind;
        put_u(e + 8, (uint64_t)s->address, 8);
        put_u(e + 16, (uint64_t)s->trytes, 8);
        put_u(e + 24, size, 8);
        if (s->kind == TC_SEG_LOAD)
            pack(s->data, s->trytes, out + offset);
        else
            memcpy(out + offset, s->text, size);
        offset += size;
    }
    put_u(out + offset, tc_crc32(out, offset), 4);
    *length = total;
    return out;
}

tc_ter_status tc_program_load(const tc_program *program, tc_machine *machine) {
    int64_t limit = 0;
    for (size_t i = 0; i < program->count; i++) {
        const tc_segment *s = &program->segments[i];
        if (s->kind != TC_SEG_LOAD) continue;
        if (s->address < 0 || s->trytes > machine->size || s->address > machine->size - s->trytes) return TC_TER_DOES_NOT_FIT;
        memcpy(machine->mem + s->address, s->data, (size_t)s->trytes * sizeof *s->data);
        if (s->address + s->trytes > limit) limit = s->address + s->trytes;
    }
    machine->limit = limit;
    machine->ip = program->entry;
    return TC_TER_OK;
}

const char *tc_ter_status_text(tc_ter_status status) {
    static const char *const text[] = {"ok", "file is truncated", "not a .ter file", "checksum mismatch",
                                       "needs a newer TAYLOR", "out of memory", "program does not fit in memory"};
    return text[status];
}
