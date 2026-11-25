#include <stdint.h>

/* Characterization of the experiment-local CAMTA instructions.
 * Configuration image is little-endian across four 64-bit vector elements.
 * Software CFG: funct6=111111, vs2=v8; execution: funct6=111110.
 * Requires the CAMTA experimental Ara2 decoder and 4 lanes.
 */
#define CAMTA_CFG_V8     0xfe800057u
#define CAMTA_V2_TO_V4  0xfa200257u

static const uint64_t cfg_zero[4] __attribute__((aligned(64))) = { 0x0000000000000000ULL, 0x0000000000000000ULL, 0x0000000000000000ULL, 0x0000000000000000ULL };
static const uint64_t cfg_identity[4] __attribute__((aligned(64))) = { 0x0000000008000000ULL, 0x0000000008000000ULL, 0x0000000008000000ULL, 0x0000000000000540ULL };
static const uint64_t cfg_tanh[4] __attribute__((aligned(64))) = { 0x00000000000007feULL, 0x0036fe2405880266ULL, 0xffb4fdd8089afff6ULL, 0x000010a001c00f01ULL };
static const uint64_t cfg_relu[4] __attribute__((aligned(64))) = { 0x0000000000000000ULL, 0x0000000000000000ULL, 0x0000000000000000ULL, 0x000000000000056fULL };
static const uint64_t cfg_abs[4] __attribute__((aligned(64))) = { 0x0000000000000000ULL, 0x0000000000000000ULL, 0x0000000000000000ULL, 0x00004f800080057fULL };
static const uint64_t cfg_exp[4] __attribute__((aligned(64))) = { 0x00d203b407f00800ULL, 0x0020015004e4069cULL, 0x000000000000000aULL, 0x00000e000f8003d0ULL };

static const int16_t src[16] __attribute__((aligned(64))) = {
    -8192, -6144, -4096, -3072, -2048, -1536, -1024, -512,
    0, 256, 512, 1024, 1536, 2048, 3072, 4096
};
static int16_t dst[16] __attribute__((aligned(64)));

/* Indexed values exported through tohost by the host-side harness.
 * Entries 0..7 are CAMTA.CFG instruction-cycle measurements (not VRF loads).
 * Entries 8..9 are nonzero, order-sensitive result fingerprints.
 */
volatile uint64_t measurements[10];

static uint64_t configure(const uint64_t *cfg) {
    uint64_t begin, end;
    __asm__ volatile (
        "vsetivli zero, 4, e64, m1, ta, ma\n\t"
        "vle64.v v8, (%2)\n\t"
        "csrr %0, cycle\n\t"
        ".word 0xfe800057\n\t"
        "csrr %1, cycle\n\t"
        : "=r"(begin), "=r"(end) : "r"(cfg) : "memory");
    return end - begin;
}

static void execute(void) {
    __asm__ volatile (
        "vsetivli zero, 16, e16, m1, ta, ma\n\t"
        "vle16.v v2, (%1)\n\t"
        ".word 0xfa200257\n\t"
        "vse16.v v4, (%0)\n\t"
        "fence rw, rw\n\t"
        : : "r"(dst), "r"(src) : "memory");
}

static uint64_t fingerprint(void) {
    uint32_t hash = 2166136261u;
    for (unsigned i = 0; i < 16; ++i) {
        uint16_t value = (uint16_t)dst[i];
        hash = (hash ^ (uint8_t)value) * 16777619u;
        hash = (hash ^ (uint8_t)(value >> 8)) * 16777619u;
    }
    /* Avoid a zero tohost return for characterization values. */
    return (hash & 0x7fffffffu) + 1u;
}

int main(void) {
    measurements[0] = configure(cfg_zero);
    execute();
    for (unsigned i = 0; i < 16; ++i) if (dst[i] != 0) return 101;

    measurements[1] = configure(cfg_identity);
    execute();
    for (unsigned i = 0; i < 16; ++i) if (dst[i] != src[i]) return 102;

    measurements[2] = configure(cfg_tanh);
    execute();
    measurements[8] = fingerprint();

    measurements[3] = configure(cfg_exp);
    execute();
    measurements[9] = fingerprint();

    /* Reconfigure after a different nonlinearity; validate old semantics. */
    /* Additional exact nonlinear modes, not only prior tanh/exp profiles. */
    measurements[4] = configure(cfg_relu);
    execute();
    for (unsigned i = 0; i < 16; ++i)
        if (dst[i] != (src[i] < 0 ? 0 : src[i])) return 105;

    measurements[5] = configure(cfg_abs);
    execute();
    for (unsigned i = 0; i < 16; ++i)
        if (dst[i] != (src[i] < 0 ? -src[i] : src[i])) return 106;

    measurements[6] = configure(cfg_zero);
    execute();
    for (unsigned i = 0; i < 16; ++i) if (dst[i] != 0) return 103;

    measurements[7] = configure(cfg_identity);
    execute();
    for (unsigned i = 0; i < 16; ++i) if (dst[i] != src[i]) return 104;

    return 0;
}
