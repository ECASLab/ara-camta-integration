#include <stdint.h>


/* Experimental Ara-local encoding:
 * funct6=111110, vm=1, vs2=v2, vs1=0, funct3=000, vd=v4, opcode=0x57.
 * Requires CAMTA_ENABLE_EXPERIMENTAL and the simulation identity-configuration bootstrap.
 */
#define CAMTA_V2_TO_V4 0xfa200257u

int main(void) {
    static const int16_t src[16] __attribute__((aligned(64))) = {
         0, 2048, -2048, 1024, -1024, 512, -512, 3072,
         -3072, 128, -128, 4096, -4096, 1, -1, 16384
    };
    static int16_t dst[16] __attribute__((aligned(64)));

    /* VL=16 is a full 4-lane 64-bit-word group; SEW16, LMUL1, unmasked. */
    __asm__ volatile (
        "vsetivli zero, 16, e16, m1, ta, ma\n\t"
        "vle16.v v2, (%1)\n\t"
        ".word 0xfa200257\n\t"
        "vse16.v v4, (%0)\n\t"
        : : "r"(dst), "r"(src) : "memory"
    );


    for (unsigned i = 0; i < 16; ++i) {
        if (dst[i] != src[i]) {
            return 1;
        }
    }

    return 0;
}
