#include "ternary/machine.h"

#include <stdlib.h>
#include <string.h>

#include "ternary/trit.h"

#define E_EOF (-1)
#define E_DENIED (-2)
#define E_UNKNOWN (-3)
#define E_BADARG (-4)
#define E_IO (-5)

static const char HEPT[] = "0123456789ABCDEFGHKMNPRTVXZ";

int tc_machine_init(tc_machine *m, int64_t memory_trytes, int64_t budget) {
    memset(m, 0, sizeof *m);
    m->mem = calloc((size_t)memory_trytes, sizeof *m->mem);
    if (!m->mem) return -1;
    m->size = memory_trytes;
    m->sp = memory_trytes;
    m->budget = budget;
    m->mode = TC_RUNNING;
    return 0;
}

void tc_machine_free(tc_machine *m) {
    free(m->mem);
    m->mem = 0;
}

int tc_view_trits(int view) {
    static const int trits[] = {0, 9, 18, 27, 81};
    return view >= 0 && view <= 4 ? trits[view] : 0;
}

static int view_trytes(int view) { return tc_view_trits(view) / TC_TRYTE; }

tc_reg tc_decode_reg(int64_t field, int *legal) {
    int row = tc_digit(field, 0) + 3 * tc_digit(field, 1);
    int view = tc_digit(field, 2) + 3 * tc_digit(field, 3);
    if (view == 0)
        *legal = row == 0;
    else if (view == 4)
        *legal = row == -4 || row == -1 || row == 2;
    else
        *legal = view >= 1 && view <= 3;
    return (tc_reg){row + 4, view};
}

static int in_memory(const tc_machine *m, int64_t address, int64_t trytes) {
    return address >= 0 && trytes <= m->size && address <= m->size - trytes;
}

static int bad_in(const tc_machine *m, int64_t address, int64_t trytes) {
    for (int64_t i = 0; i < trytes; i++)
        if (m->mem[address + i] == TC_INVALID_TRYTE) return 1;
    return 0;
}

static tc_big mem_read_big(const tc_machine *m, int64_t address, int trytes) {
    tc_big r = tc_big_from_i64(0);
    for (int i = trytes - 1; i >= 0; i--)
        r = tc_big_add(tc_big_mul(r, tc_big_pow3(TC_TRYTE)), tc_big_from_i64(m->mem[address + i]));
    return r;
}

int64_t tc_mem_read(const tc_machine *m, int64_t address, int trytes, int *bad) {
    int64_t r = 0;
    *bad = bad_in(m, address, trytes);
    for (int i = trytes - 1; i >= 0; i--) r = r * tc_pow3(TC_TRYTE) + m->mem[address + i];
    return r;
}

static void mem_write_big(tc_machine *m, int64_t address, int trytes, tc_big value) {
    for (int i = 0; i < trytes; i++) {
        tc_big t = tc_wrap_big(value, TC_TRYTE);
        m->mem[address + i] = (int16_t)tc_big_to_i64(t);
        tc_big_divmod(tc_big_sub(value, t), tc_big_pow3(TC_TRYTE), &value, 0);
    }
}

void tc_mem_write(tc_machine *m, int64_t address, int trytes, int64_t value) {
    mem_write_big(m, address, trytes, tc_big_from_i64(value));
}

static tc_big read_reg(const tc_machine *m, tc_reg r) {
    if (r.view == 0) return tc_big_from_i64(0);
    if (r.view == 4) {
        tc_big v = tc_big_from_i64(m->regs[r.row + 2]);
        v = tc_big_add(tc_big_mul(v, tc_big_pow3(TC_WORD)), tc_big_from_i64(m->regs[r.row + 1]));
        return tc_big_add(tc_big_mul(v, tc_big_pow3(TC_WORD)), tc_big_from_i64(m->regs[r.row]));
    }
    return tc_big_from_i64(tc_wrap(m->regs[r.row], tc_view_trits(r.view)));
}

static void write_reg(tc_machine *m, tc_reg r, tc_big x) {
    if (r.view == 4) {
        tc_big t = tc_wrap_big(x, TC_TRIPLE);
        for (int i = 0; i < 3; i++) {
            tc_big w = tc_wrap_big(t, TC_WORD);
            m->regs[r.row + i] = tc_big_to_i64(w);
            tc_big_divmod(tc_big_sub(t, w), tc_big_pow3(TC_WORD), &t, 0);
        }
        return;
    }
    int n = tc_view_trits(r.view);
    int64_t old = m->regs[r.row];
    m->regs[r.row] = old - tc_wrap(old, n) + tc_big_to_i64(tc_wrap_big(x, n));
}

static void fault(tc_machine *m, tc_fault code) {
    m->mode = TC_FAULTED;
    m->fault = code;
}

static void advance(tc_machine *m, int64_t next) {
    m->ip = next;
    m->steps++;
}

static void set_sign(tc_machine *m, tc_big x) {
    m->s = tc_big_sign(x);
    m->c = 0;
    m->v = 0;
}

static void write_arith(tc_machine *m, tc_reg r, tc_big exact, int carry_is_trit) {
    int n = tc_view_trits(r.view);
    tc_big wrapped = tc_wrap_big(exact, n);
    tc_big k = tc_overflow_part(exact, wrapped, n);
    write_reg(m, r, wrapped);
    m->s = tc_big_sign(wrapped);
    m->c = carry_is_trit ? (int)tc_big_to_i64(k) : 0;
    m->v = tc_big_sign(k);
}

static tc_big tritwise(const tc_instr_info *info, tc_big x, tc_big y, int n) {
    int8_t dx[TC_TRIPLE], dy[TC_TRIPLE], dz[TC_TRIPLE];
    tc_big_to_digits(x, dx, n);
    tc_big_to_digits(y, dy, n);
    for (int i = 0; i < n; i++) {
        int a = dx[i] + 1;
        int b = dy[i] + 1;
        dz[i] = info->table_arity == 2 ? info->table2[a][b] : info->table1[a];
    }
    return tc_big_from_digits(dz, n);
}

static size_t utf8(int64_t cp, char *out) {
    if (cp < 0x80) {
        out[0] = (char)cp;
        return 1;
    }
    if (cp < 0x800) {
        out[0] = (char)(0xc0 | (cp >> 6));
        out[1] = (char)(0x80 | (cp & 0x3f));
        return 2;
    }
    if (cp < 0x10000) {
        out[0] = (char)(0xe0 | (cp >> 12));
        out[1] = (char)(0x80 | ((cp >> 6) & 0x3f));
        out[2] = (char)(0x80 | (cp & 0x3f));
        return 3;
    }
    out[0] = (char)(0xf0 | (cp >> 18));
    out[1] = (char)(0x80 | ((cp >> 12) & 0x3f));
    out[2] = (char)(0x80 | ((cp >> 6) & 0x3f));
    out[3] = (char)(0x80 | (cp & 0x3f));
    return 4;
}

size_t tc_render_int(int64_t value, int format, char *out) {
    size_t n = 0;
    if (format == 0) {
        char tmp[32];
        uint64_t u = value < 0 ? (uint64_t)0 - (uint64_t)value : (uint64_t)value;
        do {
            tmp[n++] = (char)('0' + u % 10);
            u /= 10;
        } while (u);
        size_t len = 0;
        if (value < 0) out[len++] = '-';
        while (n) out[len++] = tmp[--n];
        out[len] = 0;
        return len;
    }
    if (format == 1) {
        int start = TC_WORD - 1;
        while (start > 0 && tc_digit(value, start) == 0) start--;
        for (int i = start; i >= 0; i--) {
            int d = tc_digit(value, i);
            out[n++] = d < 0 ? '-' : d > 0 ? '+' : '0';
        }
        out[n] = 0;
        return n;
    }
    for (int j = 8; j >= 0; j--) {
        int v = tc_digit(value, 3 * j) + 3 * tc_digit(value, 3 * j + 1) + 9 * tc_digit(value, 3 * j + 2) + 13;
        out[n++] = HEPT[v];
    }
    out[n] = 0;
    return n;
}

static int64_t read_path(tc_machine *m, int64_t address, int64_t length, char *path, size_t capacity) {
    size_t n = 0;
    if (length < 0 || !in_memory(m, address, length)) return E_BADARG;
    for (int64_t i = 0; i < length; i++) {
        int16_t cp = m->mem[address + i];
        if (cp <= 0 || n + 4 >= capacity) return E_BADARG;
        n += utf8(cp, path + n);
    }
    path[n] = 0;
    return 0;
}

static int arguments_read_invalid_tryte(const tc_machine *m, int64_t service, int64_t a, int64_t b, int64_t c) {
    const tc_host *h = &m->host;
    if (service == TC_SYS_OPEN) return h->open && b >= 0 && in_memory(m, a, b) && bad_in(m, a, b);
    if (service == TC_SYS_WRITE) return h->write && c >= 0 && in_memory(m, b, c) && bad_in(m, b, c);
    return 0;
}

void tc_host_call(tc_machine *m, int64_t service, int64_t next) {
    tc_host *h = &m->host;
    int64_t a = m->regs[0], b = m->regs[1], c = m->regs[2];
    if (arguments_read_invalid_tryte(m, service, a, b, c)) {
        fault(m, TC_FAULT_BADTRIT);
        return;
    }
    int64_t result = 0, error = 0;
    char text[4200];
    switch (service) {
        case TC_SYS_EXIT:
            break;
        case TC_SYS_WRITE_INT:
            if (b < 0 || b > 2)
                error = E_BADARG;
            else if (h->write_text)
                h->write_text(h->ctx, text, tc_render_int(a, (int)b, text));
            break;
        case TC_SYS_WRITE_CHAR:
            if (a < 0 || a > 0x10ffff || (a >= 0xd800 && a <= 0xdfff))
                error = E_BADARG;
            else if (h->write_text)
                h->write_text(h->ctx, text, utf8(a, text));
            break;
        case TC_SYS_READ_CHAR:
            if (!h->read_char)
                error = E_DENIED;
            else if (h->read_char(h->ctx, &result) != 0) {
                result = 0;
                error = E_EOF;
            }
            result = tc_wrap(result, TC_WORD);
            break;
        case TC_SYS_READ_INT:
            if (!h->read_int)
                error = E_DENIED;
            else if (h->read_int(h->ctx, &result) != 0) {
                result = 0;
                error = E_EOF;
            }
            result = tc_wrap(result, TC_WORD);
            break;
        case TC_SYS_OPEN:
            if (!h->open)
                error = E_DENIED;
            else if ((error = read_path(m, a, b, text, sizeof text)) == 0) {
                result = h->open(h->ctx, text, (int)c);
                if (result < 0) {
                    error = result;
                    result = 0;
                }
            }
            break;
        case TC_SYS_READ:
        case TC_SYS_WRITE: {
            int writing = service == TC_SYS_WRITE;
            if (writing ? !h->write : !h->read) {
                error = E_DENIED;
                break;
            }
            if (c < 0 || !in_memory(m, b, c)) {
                error = E_BADARG;
                break;
            }
            uint8_t *buffer = malloc((size_t)c + 1);
            if (!buffer) {
                error = E_IO;
                break;
            }
            if (writing) {
                for (int64_t i = 0; i < c && !error; i++) {
                    int16_t t = m->mem[b + i];
                    if (t < 0 || t > 255) error = E_BADARG;
                    buffer[i] = (uint8_t)t;
                }
                if (!error) result = h->write(h->ctx, a, buffer, c);
            } else {
                result = h->read(h->ctx, a, buffer, c);
                for (int64_t i = 0; i < result; i++) m->mem[b + i] = buffer[i];
            }
            free(buffer);
            if (!error && result < 0) {
                error = result;
                result = 0;
            }
            break;
        }
        case TC_SYS_CLOSE:
            if (!h->close)
                error = E_DENIED;
            else if ((result = h->close(h->ctx, a)) < 0) {
                error = result;
                result = 0;
            }
            break;
        case TC_SYS_TICKS:
            result = m->steps;
            break;
        default:
            error = E_UNKNOWN;
    }
    tc_event ev = {service, a, b, c, result, error};
    if (h->event) h->event(h->ctx, &ev);
    if (service == TC_SYS_EXIT) {
        m->mode = TC_EXITED;
        m->exit_status = a;
        m->steps++;
        return;
    }
    m->regs[0] = result;
    m->regs[1] = error;
    m->s = tc_sign(error);
    m->c = 0;
    m->v = 0;
    advance(m, next);
}

static int push_value(tc_machine *m, int trytes, tc_big value) {
    if (m->sp - trytes < m->limit) {
        fault(m, TC_FAULT_STACK);
        return 0;
    }
    m->sp -= trytes;
    mem_write_big(m, m->sp, trytes, value);
    return 1;
}

static int well_formed(const tc_instr_info *info, int64_t a, int64_t b, int long_flag, int64_t short_imm) {
    int la, lb;
    tc_reg ra = tc_decode_reg(a, &la), rb = tc_decode_reg(b, &lb);
    int imm_ok;
    if (info->format == TC_FMT_B3)
        imm_ok = long_flag == 1 && short_imm == 0;
    else if (tc_format_uses_immediate(info->format))
        imm_ok = long_flag == 0 || (long_flag == 1 && short_imm == 0);
    else
        imm_ok = long_flag == 0 && short_imm == 0;
    int a_ok, b_ok;
    switch (info->format) {
        case TC_FMT_R:
        case TC_FMT_RR:
        case TC_FMT_RI:
        case TC_FMT_RS:
        case TC_FMT_M:
            a_ok = la && ra.view != 0;
            break;
        case TC_FMT_BT:
            a_ok = tc_digit(a, 1) != 0 && tc_digit(a, 2) == 0 && tc_digit(a, 3) == 0;
            break;
        default:
            a_ok = a == 0;
    }
    if (info->format == TC_FMT_RR)
        b_ok = lb && rb.view != 0;
    else if (info->format == TC_FMT_M)
        b_ok = lb;
    else
        b_ok = b == 0;
    int jr_ok = info->opcode != TC_OP_JR || ra.view == 3;
    return imm_ok && a_ok && b_ok && jr_ok;
}

static void execute(tc_machine *m) {
    int bad;
    if (!in_memory(m, m->ip, 3)) { fault(m, TC_FAULT_MEMORY); return; }
    int64_t w = tc_mem_read(m, m->ip, 3, &bad);
    if (bad) { fault(m, TC_FAULT_BADTRIT); return; }
    int op = (int)tc_field(w, 0, 4);
    int64_t fa = tc_field(w, 4, 4), fb = tc_field(w, 8, 4), short_imm = tc_field(w, 13, 14);
    int long_flag = tc_digit(w, 12);
    const tc_instr_info *info = tc_isa_by_opcode(op);
    if (!info || !well_formed(info, fa, fb, long_flag, short_imm)) { fault(m, TC_FAULT_ILLEGAL); return; }
    int has_long = tc_format_uses_immediate(info->format) && long_flag == 1;
    int64_t imm = short_imm;
    if (has_long) {
        if (!in_memory(m, m->ip + 3, 3)) { fault(m, TC_FAULT_MEMORY); return; }
        imm = tc_mem_read(m, m->ip + 3, 3, &bad);
        if (bad) { fault(m, TC_FAULT_BADTRIT); return; }
    }
    int64_t next = m->ip + (has_long ? 6 : 3);
    int la, lb;
    tc_reg ra = tc_decode_reg(fa, &la), rb = tc_decode_reg(fb, &lb);
    int n = tc_view_trits(ra.view);
    tc_big x = read_reg(m, ra), y = read_reg(m, rb);
    tc_big yn = tc_wrap_big(y, n > 0 ? n : 1);
    tc_big bimm = tc_big_from_i64(imm);
    tc_big immn = tc_wrap_big(bimm, n > 0 ? n : 1);
    switch (op) {
        case TC_OP_NOP:
            { advance(m, next); return; }
        case TC_OP_HALT:
            m->mode = TC_EXITED;
            m->exit_status = 0;
            m->steps++;
            return;
        case TC_OP_SYS:
            { tc_host_call(m, imm, next); return; }
        case TC_OP_JMP:
            { advance(m, next + imm); return; }
        case TC_OP_JSR:
            if (!push_value(m, 3, tc_big_from_i64(next))) return;
            { advance(m, next + imm); return; }
        case TC_OP_RET: {
            if (m->sp + 3 > m->size) { fault(m, TC_FAULT_STACK); return; }
            int64_t target = tc_mem_read(m, m->sp, 3, &bad);
            if (bad) { fault(m, TC_FAULT_BADTRIT); return; }
            m->sp += 3;
            { advance(m, target); return; }
        }
        case TC_OP_JR:
            { advance(m, tc_big_to_i64(x)); return; }
        case TC_OP_BRT: {
            int cond = tc_digit(fa, 0), pol = tc_digit(fa, 1);
            int taken = pol == 1 ? m->s == cond : m->s != cond;
            { advance(m, taken ? next + imm : next); return; }
        }
        case TC_OP_BR3:
            { advance(m, next + tc_field(imm, 9 * (m->s + 1), 9)); return; }
        case TC_OP_LD:
        case TC_OP_ST: {
            tc_big address = tc_big_add(y, bimm);
            int k = view_trytes(ra.view);
            if (!tc_big_fits_i64(address) || !in_memory(m, tc_big_to_i64(address), k))
                { fault(m, TC_FAULT_MEMORY); return; }
            int64_t addr = tc_big_to_i64(address);
            if (op == TC_OP_LD) {
                if (bad_in(m, addr, k)) { fault(m, TC_FAULT_BADTRIT); return; }
                tc_big value = mem_read_big(m, addr, k);
                write_reg(m, ra, value);
                set_sign(m, value);
            } else {
                mem_write_big(m, addr, k, x);
            }
            { advance(m, next); return; }
        }
        case TC_OP_LDI:
            write_arith(m, ra, bimm, 0);
            { advance(m, next); return; }
        case TC_OP_MOV:
            write_arith(m, ra, y, 0);
            { advance(m, next); return; }
        case TC_OP_PUSH:
            if (!push_value(m, view_trytes(ra.view), x)) return;
            { advance(m, next); return; }
        case TC_OP_POP: {
            int k = view_trytes(ra.view);
            if (m->sp + k > m->size) { fault(m, TC_FAULT_STACK); return; }
            if (bad_in(m, m->sp, k)) { fault(m, TC_FAULT_BADTRIT); return; }
            tc_big value = mem_read_big(m, m->sp, k);
            m->sp += k;
            write_reg(m, ra, value);
            set_sign(m, value);
            { advance(m, next); return; }
        }
        case TC_OP_ADD:
            write_arith(m, ra, tc_big_add(x, yn), 1);
            { advance(m, next); return; }
        case TC_OP_ADC:
            write_arith(m, ra, tc_big_add(tc_big_add(x, yn), tc_big_from_i64(m->c)), 1);
            { advance(m, next); return; }
        case TC_OP_SUB:
            write_arith(m, ra, tc_big_sub(x, yn), 1);
            { advance(m, next); return; }
        case TC_OP_SBC:
            write_arith(m, ra, tc_big_add(tc_big_sub(x, yn), tc_big_from_i64(m->c)), 1);
            { advance(m, next); return; }
        case TC_OP_MUL:
            write_arith(m, ra, tc_big_mul(x, yn), 0);
            { advance(m, next); return; }
        case TC_OP_DIV:
        case TC_OP_MOD: {
            if (tc_big_is_zero(yn)) { fault(m, TC_FAULT_DIVZERO); return; }
            tc_big q, r;
            tc_big_divmod(x, yn, &q, &r);
            write_arith(m, ra, op == TC_OP_DIV ? q : r, 0);
            { advance(m, next); return; }
        }
        case TC_OP_NEG:
            write_arith(m, ra, tc_big_neg(x), 1);
            { advance(m, next); return; }
        case TC_OP_INC:
            write_arith(m, ra, tc_big_add(x, tc_big_from_i64(1)), 1);
            { advance(m, next); return; }
        case TC_OP_DEC:
            write_arith(m, ra, tc_big_sub(x, tc_big_from_i64(1)), 1);
            { advance(m, next); return; }
        case TC_OP_ADDI:
            write_arith(m, ra, tc_big_add(x, immn), 1);
            { advance(m, next); return; }
        case TC_OP_CMP:
            set_sign(m, tc_big_sub(x, y));
            { advance(m, next); return; }
        case TC_OP_CMPI:
            set_sign(m, tc_big_sub(x, bimm));
            { advance(m, next); return; }
        case TC_OP_SHL:
        case TC_OP_SHR: {
            if (imm < 0 || imm > TC_TRIPLE) { fault(m, TC_FAULT_ILLEGAL); return; }
            tc_big r;
            if (op == TC_OP_SHL) {
                r = tc_big_mul(x, tc_big_pow3((int)imm));
            } else {
                tc_big low = tc_wrap_big(x, (int)imm);
                tc_big_divmod(tc_big_sub(x, low), tc_big_pow3((int)imm), &r, 0);
            }
            write_arith(m, ra, r, 0);
            { advance(m, next); return; }
        }
        default: {
            tc_big r = tritwise(info, x, yn, n);
            write_reg(m, ra, r);
            set_sign(m, r);
            { advance(m, next); return; }
        }
    }
}

void tc_machine_step(tc_machine *m) {
    if (m->mode != TC_RUNNING) return;
    if (m->steps >= m->budget) { fault(m, TC_FAULT_BUDGET); return; }
    execute(m);
}

void tc_machine_run(tc_machine *m) {
    while (m->mode == TC_RUNNING) tc_machine_step(m);
}
