#include <stdint.h>

// Experiment-local OPIVV encoding: funct6=111111, vm=1, vs2=v8,
// vs1=0, vd=0. Not ratified RVV.
#define CAMTA_CFG_V8 0xfe800057u
#define CAMTA_V2_TO_V4 0xfa200257u

static const uint64_t identity_cfg[4] __attribute__((aligned(64))) = {
    0x0000000008000000ULL, 0x0000000008000000ULL,
    0x0000000008000000ULL, 0x0000000000000540ULL
};
static const uint64_t zero_cfg[4] __attribute__((aligned(64))) = {0,0,0,0};
static const int16_t src[16] __attribute__((aligned(64))) = {
    0, 2048, -2048, 1024, -1024, 512, -512, 3072,
    -3072, 128, -128, 4096, -4096, 1, -1, 16384
};
static int16_t dst[16] __attribute__((aligned(64)));

static void configure(const uint64_t *cfg) {
    __asm__ volatile (
        "vsetivli zero, 4, e64, m1, ta, ma\n\t"
        "vle64.v v8, (%0)\n\t"
        ".word 0xfe800057\n\t"
        : : "r"(cfg) : "memory");
}
static void execute(void) {
    __asm__ volatile (
        "vsetivli zero, 16, e16, m1, ta, ma\n\t"
        "vle16.v v2, (%1)\n\t"
        ".word 0xfa200257\n\t"
        "vse16.v v4, (%0)\n\t"
        : : "r"(dst), "r"(src) : "memory");
}
int main(void) {
    configure(zero_cfg);
    execute();
    for (unsigned i = 0; i < 16; ++i) if (dst[i] != 0) return 1;
    configure(identity_cfg);
    execute();
    for (unsigned i = 0; i < 16; ++i) if (dst[i] != src[i]) return 2;
    return 0;
}
