#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "ternary/disasm.h"
#include "ternary/machine.h"
#include "ternary/ter.h"
#include "ternary/trit.h"

#define MAX_FILES 16
#define EXIT_USAGE 120
#define EXIT_LOAD 121
#define EXIT_STATUS_CAP 99
#define EXIT_FAULT_BASE 100

typedef struct {
    FILE *events;
    const char *file_root;
    FILE *files[MAX_FILES];
    int pending;
    int64_t *values;
    int value_count, value_next;
} host_state;

static int on_read_value(void *ctx, int64_t *value) {
    host_state *h = ctx;
    if (h->value_next >= h->value_count) return -1;
    *value = h->values[h->value_next++];
    return 0;
}

static void on_event(void *ctx, const tc_event *e) {
    host_state *h = ctx;
    if (!h->events) return;
    fprintf(h->events, "{\"service\":%lld,\"a\":%lld,\"b\":%lld,\"c\":%lld,\"result\":%lld,\"error\":%lld}\n", (long long)e->service,
            (long long)e->a, (long long)e->b, (long long)e->c, (long long)e->result, (long long)e->error);
}

static void on_write(void *ctx, const char *text, size_t length) {
    (void)ctx;
    fwrite(text, 1, length, stdout);
}

static int next_byte(host_state *h) {
    if (h->pending >= 0) {
        int c = h->pending;
        h->pending = -1;
        return c;
    }
    return getchar();
}

static int on_read_char(void *ctx, int64_t *cp) {
    host_state *h = ctx;
    fflush(stdout);
    int c = next_byte(h);
    if (c == EOF) return -1;
    int extra = c >= 0xf0 ? 3 : c >= 0xe0 ? 2 : c >= 0xc0 ? 1 : 0;
    int64_t value = extra == 3 ? c & 0x07 : extra == 2 ? c & 0x0f : extra == 1 ? c & 0x1f : c;
    for (int i = 0; i < extra; i++) {
        int k = next_byte(h);
        if (k == EOF) return -1;
        value = (value << 6) | (k & 0x3f);
    }
    *cp = value;
    return 0;
}

static int on_read_int(void *ctx, int64_t *value) {
    host_state *h = ctx;
    fflush(stdout);
    int c;
    do c = next_byte(h);
    while (c == ' ' || c == '\n' || c == '\t' || c == '\r');
    if (c == EOF) return -1;
    int negative = c == '-';
    if (c == '-' || c == '+') c = next_byte(h);
    if (c < '0' || c > '9') return -1;
    int64_t v = 0;
    while (c >= '0' && c <= '9') {
        v = tc_wrap(v * 10 + (c - '0'), TC_WORD);
        c = next_byte(h);
    }
    h->pending = c;
    *value = negative ? -v : v;
    return 0;
}

static int escapes_root(const char *path) {
    if (path[0] == '/' || path[0] == '\\' || strchr(path, ':')) return 1;
    for (const char *p = path; *p;) {
        size_t n = strcspn(p, "/\\");
        if (n == 2 && p[0] == '.' && p[1] == '.') return 1;
        p += n;
        if (*p) p++;
    }
    return 0;
}

static int64_t on_open(void *ctx, const char *path, int mode) {
    host_state *h = ctx;
    if (mode != 0 && mode != 1) return -4;
    char rooted[4400];
    if (h->file_root) {
        if (escapes_root(path)) return -4;
        snprintf(rooted, sizeof rooted, "%s/%s", h->file_root, path);
        path = rooted;
    }
    for (int i = 0; i < MAX_FILES; i++)
        if (!h->files[i]) {
            h->files[i] = fopen(path, mode ? "wb" : "rb");
            return h->files[i] ? i : -5;
        }
    return -5;
}

static FILE *handle(host_state *h, int64_t id) { return id >= 0 && id < MAX_FILES ? h->files[id] : 0; }

static int64_t on_read(void *ctx, int64_t id, uint8_t *buffer, int64_t count) {
    FILE *f = handle(ctx, id);
    if (!f) return -4;
    return (int64_t)fread(buffer, 1, (size_t)count, f);
}

static int64_t on_write_file(void *ctx, int64_t id, const uint8_t *buffer, int64_t count) {
    FILE *f = handle(ctx, id);
    if (!f) return -4;
    return (int64_t)fwrite(buffer, 1, (size_t)count, f) == count ? count : -5;
}

static int64_t on_close(void *ctx, int64_t id) {
    host_state *h = ctx;
    FILE *f = handle(h, id);
    if (!f) return -4;
    h->files[id] = 0;
    return fclose(f) == 0 ? 0 : -5;
}

static uint8_t *read_file(const char *path, size_t *length) {
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    size_t capacity = 1 << 16, n = 0;
    uint8_t *data = malloc(capacity);
    size_t got;
    while (data && (got = fread(data + n, 1, capacity - n, f)) > 0) {
        n += got;
        if (n == capacity) data = realloc(data, capacity *= 2);
    }
    fclose(f);
    *length = n;
    return data;
}

static void trace_state(FILE *out, const tc_machine *m) {
    fprintf(out, "{\"step\":%lld,\"ip\":%lld,\"sp\":%lld,\"regs\":[", (long long)m->steps, (long long)m->ip,
            (long long)m->sp);
    for (int i = 0; i < 9; i++) fprintf(out, "%s%lld", i ? "," : "", (long long)m->regs[i]);
    const char *mode = m->mode == TC_RUNNING ? "run" : m->mode == TC_EXITED ? "exit" : "fault";
    fprintf(out, "],\"s\":%d,\"c\":%d,\"v\":%d,\"mode\":\"%s\",\"fault\":%d,\"exitStatus\":%lld}\n", m->s, m->c, m->v,
            mode, (int)m->fault, (long long)m->exit_status);
}

static FILE *open_output(const char *path) { return strcmp(path, "-") == 0 ? stderr : fopen(path, "w"); }

static void usage(void) {
    fputs(
        "usage: taylor run PROGRAM.ter [--budget N] [--memory TRYTES] [--allow-files] [--file-root DIR]\n"
        "                  [--events FILE] [--trace FILE] [--dump FILE] [--dump-memory ADDR:COUNT]\n"
        "                  [--input-values V,V,...]\n"
        "       taylor disasm PROGRAM.ter\n"
        "FILE may be - for standard error.\n",
        stderr);
}

static int parse_values(const char *text, host_state *h) {
    size_t capacity = 0;
    for (const char *p = text; *p;) {
        int negative = *p == '-';
        p += negative;
        if (*p < '0' || *p > '9') return -1;
        int64_t v = 0;
        while (*p >= '0' && *p <= '9') v = tc_wrap(v * 10 + (*p++ - '0'), TC_WORD);
        if (*p == ',' && !*++p) return -1;
        if (*p == '-' && p[-1] != ',') return -1;
        if ((size_t)h->value_count == capacity) {
            int64_t *grown = realloc(h->values, sizeof *h->values * (capacity = capacity * 2 + 16));
            if (!grown) return -1;
            h->values = grown;
        }
        h->values[h->value_count++] = negative ? -v : v;
    }
    return 0;
}

static int disasm(const tc_program *p) {
    for (size_t i = 0; i < p->count; i++) {
        const tc_segment *s = &p->segments[i];
        if (s->kind != TC_SEG_LOAD) continue;
        for (int64_t t = 0; t + 3 <= s->trytes;) {
            int64_t w = s->data[t] + s->data[t + 1] * tc_pow3(9) + s->data[t + 2] * tc_pow3(18);
            int64_t next = 0;
            int has_next = t + 6 <= s->trytes;
            if (has_next) next = s->data[t + 3] + s->data[t + 4] * tc_pow3(9) + s->data[t + 5] * tc_pow3(18);
            char text[160];
            int words = tc_disassemble(w, next, has_next, text, sizeof text);
            printf("%8lld  %s\n", (long long)(s->address + t), text);
            t += 3 * words;
        }
    }
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 3 || (strcmp(argv[1], "run") != 0 && strcmp(argv[1], "disasm") != 0)) {
        usage();
        return EXIT_USAGE;
    }
    int64_t budget = 100000000, memory = TC_DEFAULT_MEMORY, dump_addr = 0, dump_count = 0;
    int allow_files = 0;
    const char *trace_path = 0, *dump_path = 0, *events_path = 0, *input_values = 0, *file_root = 0;
    for (int i = 3; i < argc; i++) {
        const char *a = argv[i];
        const char *v = i + 1 < argc ? argv[i + 1] : 0;
        if (strcmp(a, "--allow-files") == 0)
            allow_files = 1;
        else if (v && strcmp(a, "--budget") == 0)
            budget = strtoll(argv[++i], 0, 10);
        else if (v && strcmp(a, "--memory") == 0)
            memory = strtoll(argv[++i], 0, 10);
        else if (v && strcmp(a, "--trace") == 0)
            trace_path = argv[++i];
        else if (v && strcmp(a, "--dump") == 0)
            dump_path = argv[++i];
        else if (v && strcmp(a, "--events") == 0)
            events_path = argv[++i];
        else if (v && strcmp(a, "--input-values") == 0)
            input_values = argv[++i];
        else if (v && strcmp(a, "--file-root") == 0)
            file_root = argv[++i];
        else if (v && strcmp(a, "--dump-memory") == 0) {
            if (sscanf(argv[++i], "%lld:%lld", (long long *)&dump_addr, (long long *)&dump_count) != 2) {
                usage();
                return EXIT_USAGE;
            }
        } else {
            usage();
            return EXIT_USAGE;
        }
    }
    host_state host = {0};
    host.pending = -1;
    host.file_root = file_root;
    if (memory < 1 || budget < 0 || (input_values && parse_values(input_values, &host) != 0)) {
        free(host.values);
        usage();
        return EXIT_USAGE;
    }
    size_t length;
    uint8_t *bytes = read_file(argv[2], &length);
    if (!bytes) {
        fprintf(stderr, "taylor: cannot read %s: %s\n", argv[2], strerror(errno));
        return EXIT_LOAD;
    }
    tc_program program;
    tc_ter_status status = tc_ter_decode(bytes, length, &program);
    free(bytes);
    if (status == TC_TER_NEWER_VERSION) {
        fprintf(stderr, "taylor: fault VERSION\n");
        return EXIT_FAULT_BASE + TC_FAULT_VERSION;
    }
    if (status != TC_TER_OK) {
        fprintf(stderr, "taylor: %s: %s\n", argv[2], tc_ter_status_text(status));
        return EXIT_LOAD;
    }
    if (strcmp(argv[1], "disasm") == 0) return disasm(&program);

    tc_machine m;
    if (tc_machine_init(&m, memory, budget) != 0) {
        fprintf(stderr, "taylor: cannot allocate %lld trytes\n", (long long)memory);
        return EXIT_LOAD;
    }
    if ((status = tc_program_load(&program, &m)) != TC_TER_OK) {
        fprintf(stderr, "taylor: %s\n", tc_ter_status_text(status));
        return EXIT_LOAD;
    }
    if (events_path && !(host.events = open_output(events_path))) {
        fprintf(stderr, "taylor: cannot write %s\n", events_path);
        return EXIT_USAGE;
    }
    m.host = (tc_host){&host, on_event, on_read_char, on_read_int, on_write, 0, 0, 0, 0};
    if (input_values) {
        m.host.read_char = on_read_value;
        m.host.read_int = on_read_value;
    }
    if (allow_files) {
        m.host.open = on_open;
        m.host.read = on_read;
        m.host.write = on_write_file;
        m.host.close = on_close;
    }
    FILE *trace = trace_path ? open_output(trace_path) : 0;
    if (trace) trace_state(trace, &m);
    while (m.mode == TC_RUNNING) {
        tc_machine_step(&m);
        if (trace) trace_state(trace, &m);
    }
    fflush(stdout);
    if (dump_path) {
        FILE *d = open_output(dump_path);
        if (d) {
            trace_state(d, &m);
            if (dump_count > 0 && dump_addr >= 0 && dump_addr + dump_count <= m.size) {
                fprintf(d, "{\"memory\":%lld,\"trytes\":[", (long long)dump_addr);
                for (int64_t i = 0; i < dump_count; i++)
                    fprintf(d, "%s%d", i ? "," : "", m.mem[dump_addr + i] == TC_INVALID_TRYTE ? 99999 : m.mem[dump_addr + i]);
                fprintf(d, "]}\n");
            }
            if (d != stderr) fclose(d);
        }
    }
    if (trace && trace != stderr) fclose(trace);
    if (host.events && host.events != stderr) fclose(host.events);
    int code;
    if (m.mode == TC_FAULTED) {
        fprintf(stderr, "taylor: fault %s at ip %lld\n", tc_fault_names[m.fault], (long long)m.ip);
        code = EXIT_FAULT_BASE + m.fault;
    } else {
        code = m.exit_status >= 0 && m.exit_status <= EXIT_STATUS_CAP ? (int)m.exit_status : EXIT_STATUS_CAP;
    }
    free(host.values);
    tc_machine_free(&m);
    tc_program_free(&program);
    return code;
}
