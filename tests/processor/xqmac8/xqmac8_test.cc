#include <stdint.h>

// ============================================================
// HTIF tohost / fromhost
// ============================================================

volatile uint64_t tohost
    __attribute__((section(".tohost"), aligned(8))) = 0;

volatile uint64_t fromhost
    __attribute__((section(".fromhost"), aligned(8))) = 0;


// ============================================================
// Xqmac8 instruction wrapper
//
// xqmac8 rd, rs1, rs2, rs3
//
// rd = rs3 + sum(signed(rs1[i]) * signed(rs2[i]))
//
// All arithmetic wraps modulo 2^64.
// ============================================================

static inline uint64_t xqmac8(
    uint64_t packed_a,
    uint64_t packed_b,
    uint64_t acc
) {
    uint64_t result;

    asm volatile (
        ".insn r4 0x0B, 0, 0, %0, %1, %2, %3"
        : "=&r"(result)
        : "r"(packed_a),
          "r"(packed_b),
          "r"(acc)
    );

    return result;
}


// ============================================================
// Explicit register-alias tests
//
// These wrappers intentionally make rd alias one source.
// ============================================================

// rd == rs1
static inline uint64_t xqmac8_alias_rs1(
    uint64_t a,
    uint64_t b,
    uint64_t acc
) {
    asm volatile (
        ".insn r4 0x0B, 0, 0, %0, %0, %1, %2"
        : "+r"(a)
        : "r"(b), "r"(acc)
    );

    return a;
}


// rd == rs2
static inline uint64_t xqmac8_alias_rs2(
    uint64_t a,
    uint64_t b,
    uint64_t acc
) {
    asm volatile (
        ".insn r4 0x0B, 0, 0, %0, %1, %0, %2"
        : "+r"(b)
        : "r"(a), "r"(acc)
    );

    return b;
}


// rd == rs3
static inline uint64_t xqmac8_alias_rs3(
    uint64_t a,
    uint64_t b,
    uint64_t acc
) {
    asm volatile (
        ".insn r4 0x0B, 0, 0, %0, %1, %2, %0"
        : "+r"(acc)
        : "r"(a), "r"(b)
    );

    return acc;
}


// ============================================================
// Scalar reference implementation
// ============================================================

static uint64_t xqmac8_reference(
    uint64_t packed_a,
    uint64_t packed_b,
    uint64_t acc
) {
    uint64_t sum = acc;

    for (int i = 0; i < 8; i++) {
        uint8_t a_raw =
            (packed_a >> (8 * i)) & 0xFF;

        uint8_t b_raw =
            (packed_b >> (8 * i)) & 0xFF;

        int32_t a = (int32_t)a_raw;
        int32_t b = (int32_t)b_raw;

        if (a >= 128) {
            a -= 256;
        }

        if (b >= 128) {
            b -= 256;
        }

        int64_t product = (int64_t)a * (int64_t)b;

        // Unsigned addition provides modulo-2^64 behavior.
        sum += (uint64_t)product;
    }

    return sum;
}


// ============================================================
// Test utilities
// ============================================================

static bool check_case(
    uint64_t a,
    uint64_t b,
    uint64_t acc
) {
    uint64_t expected =
        xqmac8_reference(a, b, acc);

    uint64_t actual =
        xqmac8(a, b, acc);

    return actual == expected;
}


static uint64_t pack_lanes(const int8_t lanes[8]) {
    uint64_t packed = 0;

    for (int i = 0; i < 8; i++) {
        packed |=
            ((uint64_t)(uint8_t)lanes[i]) << (8 * i);
    }

    return packed;
}


// ============================================================
// Deterministic pseudo-random generator
// ============================================================

static uint64_t random_state =
    0x123456789ABCDEF0ULL;

static uint64_t next_random(void) {
    uint64_t x = random_state;

    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;

    random_state = x;

    return x;
}

// ------------------------------------------------------------
// Processor pipeline regression helpers
// ------------------------------------------------------------

static volatile uint64_t xqmac8_load_data
    __attribute__((aligned(8))) = 0xFEDCBA9876543210ULL;


// ALU -> Xqmac8: producer writes rs1
static inline uint64_t test_alu_to_xqmac8_rs1(
    uint64_t b, uint64_t acc)
{
    uint64_t out;

    asm volatile (
        "addi t0, zero, 5\n\t"
        ".insn r4 0x0B, 0, 0, t1, t0, %[b], %[acc]\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [b] "r"(b), [acc] "r"(acc)
        : "t0", "t1"
    );

    return out;
}


// ALU -> Xqmac8: producer writes rs2
static inline uint64_t test_alu_to_xqmac8_rs2(
    uint64_t a, uint64_t acc)
{
    uint64_t out;

    asm volatile (
        "addi t0, zero, 5\n\t"
        ".insn r4 0x0B, 0, 0, t1, %[a], t0, %[acc]\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [acc] "r"(acc)
        : "t0", "t1"
    );

    return out;
}


// ALU -> Xqmac8: producer writes rs3
static inline uint64_t test_alu_to_xqmac8_rs3(
    uint64_t a, uint64_t b)
{
    uint64_t out;

    asm volatile (
        "addi t0, zero, 5\n\t"
        ".insn r4 0x0B, 0, 0, t1, %[a], %[b], t0\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [b] "r"(b)
        : "t0", "t1"
    );

    return out;
}


// Back-to-back Xqmac8: first result becomes second rs1
static inline uint64_t test_xqmac8_chain_rs1(
    uint64_t a, uint64_t b, uint64_t acc)
{
    uint64_t out;

    asm volatile (
        ".insn r4 0x0B, 0, 0, t0, %[a], %[b], %[acc]\n\t"
        ".insn r4 0x0B, 0, 0, t1, t0, %[b], %[acc]\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [b] "r"(b), [acc] "r"(acc)
        : "t0", "t1"
    );

    return out;
}


// Back-to-back Xqmac8: first result becomes second rs2
static inline uint64_t test_xqmac8_chain_rs2(
    uint64_t a, uint64_t b, uint64_t acc)
{
    uint64_t out;

    asm volatile (
        ".insn r4 0x0B, 0, 0, t0, %[a], %[b], %[acc]\n\t"
        ".insn r4 0x0B, 0, 0, t1, %[a], t0, %[acc]\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [b] "r"(b), [acc] "r"(acc)
        : "t0", "t1"
    );

    return out;
}


// Back-to-back Xqmac8: first result becomes second rs3
static inline uint64_t test_xqmac8_chain_rs3(
    uint64_t a, uint64_t b, uint64_t acc)
{
    uint64_t out;

    asm volatile (
        ".insn r4 0x0B, 0, 0, t0, %[a], %[b], %[acc]\n\t"
        ".insn r4 0x0B, 0, 0, t1, %[a], %[b], t0\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [b] "r"(b), [acc] "r"(acc)
        : "t0", "t1"
    );

    return out;
}


// Load -> Xqmac8: loaded value becomes rs1
static inline uint64_t test_load_to_xqmac8_rs1(
    uint64_t b, uint64_t acc, const volatile uint64_t *ptr)
{
    uint64_t out;

    asm volatile (
        "ld t0, 0(%[ptr])\n\t"
        ".insn r4 0x0B, 0, 0, t1, t0, %[b], %[acc]\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [b] "r"(b), [acc] "r"(acc), [ptr] "r"(ptr)
        : "t0", "t1", "memory"
    );

    return out;
}


// Load -> Xqmac8: loaded value becomes rs2
static inline uint64_t test_load_to_xqmac8_rs2(
    uint64_t a, uint64_t acc, const volatile uint64_t *ptr)
{
    uint64_t out;

    asm volatile (
        "ld t0, 0(%[ptr])\n\t"
        ".insn r4 0x0B, 0, 0, t1, %[a], t0, %[acc]\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [acc] "r"(acc), [ptr] "r"(ptr)
        : "t0", "t1", "memory"
    );

    return out;
}


// Load -> Xqmac8: loaded value becomes rs3
static inline uint64_t test_load_to_xqmac8_rs3(
    uint64_t a, uint64_t b, const volatile uint64_t *ptr)
{
    uint64_t out;

    asm volatile (
        "ld t0, 0(%[ptr])\n\t"
        ".insn r4 0x0B, 0, 0, t1, %[a], %[b], t0\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [b] "r"(b), [ptr] "r"(ptr)
        : "t0", "t1", "memory"
    );

    return out;
}


// MUL -> Xqmac8: multiplication result becomes rs1
static inline uint64_t test_mul_to_xqmac8_rs1(
    uint64_t b, uint64_t lhs, uint64_t rhs, uint64_t acc)
{
    uint64_t out;

    asm volatile (
        "mul t0, %[lhs], %[rhs]\n\t"
        ".insn r4 0x0B, 0, 0, t1, t0, %[b], %[acc]\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [b] "r"(b), [lhs] "r"(lhs),
          [rhs] "r"(rhs), [acc] "r"(acc)
        : "t0", "t1"
    );

    return out;
}


// MUL -> Xqmac8: multiplication result becomes rs2
static inline uint64_t test_mul_to_xqmac8_rs2(
    uint64_t a, uint64_t lhs, uint64_t rhs, uint64_t acc)
{
    uint64_t out;

    asm volatile (
        "mul t0, %[lhs], %[rhs]\n\t"
        ".insn r4 0x0B, 0, 0, t1, %[a], t0, %[acc]\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [lhs] "r"(lhs),
          [rhs] "r"(rhs), [acc] "r"(acc)
        : "t0", "t1"
    );

    return out;
}


// MUL -> Xqmac8: multiplication result becomes rs3
static inline uint64_t test_mul_to_xqmac8_rs3(
    uint64_t a, uint64_t b, uint64_t lhs, uint64_t rhs)
{
    uint64_t out;

    asm volatile (
        "mul t0, %[lhs], %[rhs]\n\t"
        ".insn r4 0x0B, 0, 0, t1, %[a], %[b], t0\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [b] "r"(b),
          [lhs] "r"(lhs), [rhs] "r"(rhs)
        : "t0", "t1"
    );

    return out;
}


// Xqmac8 -> ordinary ALU consumer
static inline uint64_t test_xqmac8_to_alu(
    uint64_t a, uint64_t b, uint64_t acc)
{
    uint64_t out;

    asm volatile (
        ".insn r4 0x0B, 0, 0, t0, %[a], %[b], %[acc]\n\t"
        "addi t1, t0, 0\n\t"
        "mv %[out], t1"
        : [out] "=&r"(out)
        : [a] "r"(a), [b] "r"(b), [acc] "r"(acc)
        : "t0", "t1"
    );

    return out;
}


// Xqmac8 -> register-file writeback -> read
static inline uint64_t test_xqmac8_register_readback(
    uint64_t a, uint64_t b, uint64_t acc)
{
    uint64_t out;

    asm volatile (
        ".insn r4 0x0B, 0, 0, t0, %[a], %[b], %[acc]\n\t"
        "nop\n\t"
        "nop\n\t"
        "nop\n\t"
        "mv %[out], t0"
        : [out] "=&r"(out)
        : [a] "r"(a), [b] "r"(b), [acc] "r"(acc)
        : "t0"
    );

    return out;
}

// ============================================================
// Main test
// ============================================================

int main(void) {
    uint64_t a;
    uint64_t b;
    uint64_t acc;

    // --------------------------------------------------------
    // Test 1: Mixed positive and negative INT8 values
    // --------------------------------------------------------

    {
        const int8_t A[8] = {
            1, -2, 3, -4, 127, -128, 0, 64
        };

        const int8_t B[8] = {
            -1, 2, -3, 4, 127, -128, 99, -64
        };

        a = pack_lanes(A);
        b = pack_lanes(B);
        acc = 123456789;

        if (!check_case(a, b, acc)) {
            tohost = (1ULL << 1) | 1;
            return 1;
        }
    }


    // --------------------------------------------------------
    // Test 2: All lanes use maximum positive INT8
    // --------------------------------------------------------

    {
        const int8_t A[8] = {
            127, 127, 127, 127,
            127, 127, 127, 127
        };

        const int8_t B[8] = {
            127, 127, 127, 127,
            127, 127, 127, 127
        };

        a = pack_lanes(A);
        b = pack_lanes(B);
        acc = 0;

        if (!check_case(a, b, acc)) {
            tohost = (2ULL << 1) | 1;
            return 2;
        }
    }


    // --------------------------------------------------------
    // Test 3: All lanes use minimum negative INT8
    // --------------------------------------------------------

    {
        const int8_t A[8] = {
            -128, -128, -128, -128,
            -128, -128, -128, -128
        };

        const int8_t B[8] = {
            -128, -128, -128, -128,
            -128, -128, -128, -128
        };

        a = pack_lanes(A);
        b = pack_lanes(B);
        acc = 0;

        if (!check_case(a, b, acc)) {
            tohost = (3ULL << 1) | 1;
            return 3;
        }
    }


    // --------------------------------------------------------
    // Test 4: Zero activation
    // --------------------------------------------------------

    {
        a = 0;
        b = 0x807F0102FE03FC04ULL;
        acc = 0x123456789ABCDEF0ULL;

        if (!check_case(a, b, acc)) {
            tohost = (4ULL << 1) | 1;
            return 4;
        }
    }


    // --------------------------------------------------------
    // Test 5: Zero weights
    // --------------------------------------------------------

    {
        a = 0x807F0102FE03FC04ULL;
        b = 0;
        acc = 0xFEDCBA9876543210ULL;

        if (!check_case(a, b, acc)) {
            tohost = (5ULL << 1) | 1;
            return 5;
        }
    }


    // --------------------------------------------------------
    // Test 6: Non-zero accumulator
    // --------------------------------------------------------

    {
        a = 0x0102030405060708ULL;
        b = 0x0101010101010101ULL;
        acc = 0x123456789ABCDEF0ULL;

        if (!check_case(a, b, acc)) {
            tohost = (6ULL << 1) | 1;
            return 6;
        }
    }


    // --------------------------------------------------------
    // Test 7: Positive overflow (modulo 2^64)
    // --------------------------------------------------------

    {
        const int8_t A[8] = {
            1, 1, 1, 1, 1, 1, 1, 1
        };

        const int8_t B[8] = {
            1, 1, 1, 1, 1, 1, 1, 1
        };

        a = pack_lanes(A);
        b = pack_lanes(B);
        acc = UINT64_MAX - 3;

        if (!check_case(a, b, acc)) {
            tohost = (7ULL << 1) | 1;
            return 7;
        }
    }


    // --------------------------------------------------------
    // Test 8: Negative accumulation / underflow
    // --------------------------------------------------------

    {
        const int8_t A[8] = {
            1, 1, 1, 1, 1, 1, 1, 1
        };

        const int8_t B[8] = {
            -1, -1, -1, -1, -1, -1, -1, -1
        };

        a = pack_lanes(A);
        b = pack_lanes(B);
        acc = 2;

        if (!check_case(a, b, acc)) {
            tohost = (8ULL << 1) | 1;
            return 8;
        }
    }


    // --------------------------------------------------------
    // Test 9: Source register independence
    // --------------------------------------------------------

    {
        const uint64_t original_a =
            0x807F0102FE03FC04ULL;

        const uint64_t original_b =
            0x0102030405060708ULL;

        const uint64_t original_acc =
            0x123456789ABCDEF0ULL;

        volatile uint64_t source_a = original_a;
        volatile uint64_t source_b = original_b;
        volatile uint64_t source_acc = original_acc;

        uint64_t result = xqmac8(
            source_a,
            source_b,
            source_acc
        );

        if (result != xqmac8_reference(
                original_a,
                original_b,
                original_acc)) {
            tohost = (9ULL << 1) | 1;
            return 9;
        }

        if (source_a != original_a ||
            source_b != original_b ||
            source_acc != original_acc) {
            tohost = (10ULL << 1) | 1;
            return 10;
        }
    }


    // --------------------------------------------------------
    // Test 10: rd aliases rs1
    // --------------------------------------------------------

    {
        a = 0x0102030405060708ULL;
        b = 0x0101010101010101ULL;
        acc = 100;

        uint64_t expected =
            xqmac8_reference(a, b, acc);

        uint64_t actual =
            xqmac8_alias_rs1(a, b, acc);

        if (actual != expected) {
            tohost = (11ULL << 1) | 1;
            return 11;
        }
    }


    // --------------------------------------------------------
    // Test 11: rd aliases rs2
    // --------------------------------------------------------

    {
        a = 0x0102030405060708ULL;
        b = 0x0101010101010101ULL;
        acc = 100;

        uint64_t expected =
            xqmac8_reference(a, b, acc);

        uint64_t actual =
            xqmac8_alias_rs2(a, b, acc);

        if (actual != expected) {
            tohost = (12ULL << 1) | 1;
            return 12;
        }
    }


    // --------------------------------------------------------
    // Test 12: rd aliases rs3
    // --------------------------------------------------------

    {
        a = 0x0102030405060708ULL;
        b = 0x0101010101010101ULL;
        acc = 100;

        uint64_t expected =
            xqmac8_reference(a, b, acc);

        uint64_t actual =
            xqmac8_alias_rs3(a, b, acc);

        if (actual != expected) {
            tohost = (13ULL << 1) | 1;
            return 13;
        }
    }


    // --------------------------------------------------------
    // Test 13: 256 deterministic random test cases
    // --------------------------------------------------------

    for (int i = 0; i < 256; i++) {
        a = next_random();
        b = next_random();
        acc = next_random();

        if (!check_case(a, b, acc)) {
            tohost = (14ULL << 1) | 1;
            return 14;
        }
    }

    // --------------------------------------------------------
    // Test 14: ALU -> Xqmac8 forwarding (rs1, rs2, rs3)
    // --------------------------------------------------------

    a = 0x0102030405060708ULL;
    b = 0x1112131415161718ULL;
    acc = 0x123456789ABCDEF0ULL;

    {
        uint64_t expected = xqmac8_reference(5, b, acc);
        uint64_t actual = test_alu_to_xqmac8_rs1(b, acc);
        if (actual != expected) {
            tohost = (15ULL << 1) | 1;
            return 15;
        }
    }

    {
        uint64_t expected = xqmac8_reference(a, 5, acc);
        uint64_t actual = test_alu_to_xqmac8_rs2(a, acc);
        if (actual != expected) {
            tohost = (16ULL << 1) | 1;
            return 16;
        }
    }

    {
        uint64_t expected = xqmac8_reference(a, b, 5);
        uint64_t actual = test_alu_to_xqmac8_rs3(a, b);
        if (actual != expected) {
            tohost = (17ULL << 1) | 1;
            return 17;
        }
    }


    // --------------------------------------------------------
    // Test 15: Back-to-back Xqmac8 forwarding (rs1, rs2, rs3)
    // --------------------------------------------------------

    a = 0x0102030405060708ULL;
    b = 0x1112131415161718ULL;
    acc = 0x123456789ABCDEF0ULL;

    {
        uint64_t first = xqmac8_reference(a, b, acc);
        uint64_t expected = xqmac8_reference(first, b, acc);
        uint64_t actual = test_xqmac8_chain_rs1(a, b, acc);
        if (actual != expected) {
            tohost = (18ULL << 1) | 1;
            return 18;
        }
    }

    {
        uint64_t first = xqmac8_reference(a, b, acc);
        uint64_t expected = xqmac8_reference(a, first, acc);
        uint64_t actual = test_xqmac8_chain_rs2(a, b, acc);
        if (actual != expected) {
            tohost = (19ULL << 1) | 1;
            return 19;
        }
    }

    {
        uint64_t first = xqmac8_reference(a, b, acc);
        uint64_t expected = xqmac8_reference(a, b, first);
        uint64_t actual = test_xqmac8_chain_rs3(a, b, acc);
        if (actual != expected) {
            tohost = (20ULL << 1) | 1;
            return 20;
        }
    }


    // --------------------------------------------------------
    // Test 16: Load-use hazard (rs1, rs2, rs3)
    // --------------------------------------------------------

    {
        uint64_t loaded = xqmac8_load_data;

        uint64_t expected = xqmac8_reference(loaded, b, acc);
        uint64_t actual =
            test_load_to_xqmac8_rs1(b, acc, &xqmac8_load_data);

        if (actual != expected) {
            tohost = (21ULL << 1) | 1;
            return 21;
        }
    }

    {
        uint64_t loaded = xqmac8_load_data;

        uint64_t expected = xqmac8_reference(a, loaded, acc);
        uint64_t actual =
            test_load_to_xqmac8_rs2(a, acc, &xqmac8_load_data);

        if (actual != expected) {
            tohost = (22ULL << 1) | 1;
            return 22;
        }
    }

    {
        uint64_t loaded = xqmac8_load_data;

        uint64_t expected = xqmac8_reference(a, b, loaded);
        uint64_t actual =
            test_load_to_xqmac8_rs3(a, b, &xqmac8_load_data);

        if (actual != expected) {
            tohost = (23ULL << 1) | 1;
            return 23;
        }
    }


    // --------------------------------------------------------
    // Test 17: MDU dependency (rs1, rs2, rs3)
    // --------------------------------------------------------

    {
        uint64_t lhs = 7;
        uint64_t rhs = 9;
        uint64_t product = lhs * rhs;

        uint64_t expected = xqmac8_reference(product, b, acc);
        uint64_t actual =
            test_mul_to_xqmac8_rs1(b, lhs, rhs, acc);

        if (actual != expected) {
            tohost = (24ULL << 1) | 1;
            return 24;
        }
    }

    {
        uint64_t lhs = 7;
        uint64_t rhs = 9;
        uint64_t product = lhs * rhs;

        uint64_t expected = xqmac8_reference(a, product, acc);
        uint64_t actual =
            test_mul_to_xqmac8_rs2(a, lhs, rhs, acc);

        if (actual != expected) {
            tohost = (25ULL << 1) | 1;
            return 25;
        }
    }

    {
        uint64_t lhs = 7;
        uint64_t rhs = 9;
        uint64_t product = lhs * rhs;

        uint64_t expected = xqmac8_reference(a, b, product);
        uint64_t actual =
            test_mul_to_xqmac8_rs3(a, b, lhs, rhs);

        if (actual != expected) {
            tohost = (26ULL << 1) | 1;
            return 26;
        }
    }


    // --------------------------------------------------------
    // Test 18: Xqmac8 result forwarding to ordinary ALU
    // --------------------------------------------------------

    {
        uint64_t expected = xqmac8_reference(a, b, acc);
        uint64_t actual = test_xqmac8_to_alu(a, b, acc);

        if (actual != expected) {
            tohost = (27ULL << 1) | 1;
            return 27;
        }
    }


    // --------------------------------------------------------
    // Test 19: Xqmac8 register-file writeback/readback
    // --------------------------------------------------------

    {
        uint64_t expected = xqmac8_reference(a, b, acc);
        uint64_t actual = test_xqmac8_register_readback(a, b, acc);

        if (actual != expected) {
            tohost = (28ULL << 1) | 1;
            return 28;
        }
    }


    // --------------------------------------------------------
    // All tests passed
    //
    // HTIF convention:
    //   tohost = 1 -> exit code 0
    // --------------------------------------------------------

    asm volatile ("fence iorw, iorw" ::: "memory");

    tohost = 1;

    return 0;
}
