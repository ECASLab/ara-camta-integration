#include <stdint.h>

/* Experimental VCAMTA: OPIVV funct6=111110, vm=1, vs2=v2, vd=v4. */
#define VCAMTA_V2_V4 0xfa200257u
#define MAX_VL 128u

static int16_t src[MAX_VL] __attribute__((aligned(64)));
static int16_t dst[MAX_VL] __attribute__((aligned(64)));

/* All chosen values are exact multiples of 1/4 in Q5.11, and |x| <= 2.5.
 * Therefore x*x is exactly representable and no reference rounding ambiguity arises.
 */
static const int16_t patterns[16] = {
    0, 512, -512, 1024, -1024, 1536, -1536, 2048,
    -2048, 2560, -2560, 3072, -3072, 4096, -4096, 5120
};

static int run_case(unsigned vl, unsigned seed) {
    unsigned i;
    for (i = 0; i < MAX_VL; ++i) {
        src[i] = patterns[(i + seed) & 15u];
        dst[i] = (int16_t)0x5a5a;
    }

    /* LMUL1, SEW16, unmasked; VL values restricted to multiples of 16.
     * vsetvli is used instead of vsetivli because VL may exceed 31.
     */
    __asm__ volatile (
        "vsetvli zero, %2, e16, m1, ta, ma\n\t"
        "vle16.v v2, (%1)\n\t"
        ".word 0xfa200257\n\t"
        "vse16.v v4, (%0)\n\t"
        : : "r"(dst), "r"(src), "r"(vl) : "memory"
    );

    for (i = 0; i < vl; ++i) {
        int32_t x = src[i];
        int16_t expected = (int16_t)((x * x) / 2048);
        if (dst[i] != expected)
            return (int)(i + 1u);
    }
    return 0;
}

int main(void) {
    const unsigned lengths[] = {16u, 64u, 128u, 16u};
    unsigned k;
    for (k = 0; k < (sizeof(lengths) / sizeof(lengths[0])); ++k) {
        int mismatch = run_case(lengths[k], k * 3u);
        if (mismatch != 0) return 1 + (int)k;
    }
    return 0;
}
