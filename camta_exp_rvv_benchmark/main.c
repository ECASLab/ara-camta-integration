#include <stdint.h>
#include <stddef.h>
/* CAMTA vs RVV: recovered CAMTA exp profile, Q5.11, NONE symmetry.
 * Regions: CONST below -4; cubic for [-4,-1]; cubic for (-1,0].
 * Supported benchmark domain [-8,0] inclusive, SEW16 LMUL1.
 * Both paths include vector load, compute, store, and fence.
 */
#define NMAX 256u
#define LQ (-8192) /* -4 Q5.11 */
#define RQ (-2048) /* -1 Q5.11 */
#define R0_A3 (0)
#define R0_A2 (0)
#define R0_A1 (0)
#define R0_A0 (10) /* 0.0048828125 */
#define R1_A3 (32)
#define R1_A2 (336)
#define R1_A1 (1252)
#define R1_A0 (1692)
#define R2_A3 (210)
#define R2_A2 (948)
#define R2_A1 (2032)
#define R2_A0 (2048)
static int16_t input[NMAX] __attribute__((aligned(64)));
static int16_t camta_output[NMAX] __attribute__((aligned(64)));
static int16_t rvv_output[NMAX] __attribute__((aligned(64)));
volatile uint64_t exp_camta_cycles[4];
volatile uint64_t exp_rvv_cycles[4];
volatile uint32_t exp_case_done;
volatile uint32_t exp_mismatch_index;
static inline uint64_t cycle(void) {
    uint64_t v; __asm__ volatile("rdcycle %0" : "=r"(v) :: "memory"); return v;
}
/* Explicit signed arithmetic shift, with stage results constrained to 24 bits.
 * For this fitted domain/profile every accumulator and 32-bit vector MAC product
 * has been range-checked offline; no overflow arises.
 */
static int16_t camta_model(int16_t raw_x) {
    int32_t x=(int32_t)raw_x;
    if (x < LQ) return (int16_t)R0_A0;
    int32_t a3,a2,a1,a0;
    if (x > RQ) {
        a3=R2_A3; a2=R2_A2; a1=R2_A1; a0=R2_A0;
    } else {
        a3=R1_A3; a2=R1_A2; a1=R1_A1; a0=R1_A0;
    }
    int32_t t2=((a3*x)>>7)+(a2<<4);
    int32_t t1=((t2*x)>>11)+(a1<<4);
    int32_t t0=((t1*x)>>11)+(a0<<4);
    return (int16_t)(t0>>4);
}
/* Exercise each region and both exact threshold values. */
static void fill(unsigned n, unsigned seed) {
    static const int16_t values[32] = {
        -16384,-15872,-15360,-14336,-13312,-12288,-11264,-10240,
        -9216,-8704,-8192,-7936,-7680,-7168,-6656,-6144,
        -5632,-5120,-4608,-4096,-3584,-3072,-2560,-2048,
        -1792,-1536,-1280,-1024,-768,-512,-256,0
    };
    for (unsigned i=0;i<n;++i) {
        input[i]=values[(i*11u+seed*5u)&31u];
        camta_output[i]=(int16_t)0x5A5A;
        rvv_output[i]=(int16_t)0x5A5A;
    }
}
static void camta_eval(unsigned n) {
    __asm__ volatile (
        "vsetvli zero, %[n], e16, m1, ta, ma\n\t"
        "vle16.v v2, (%[src])\n\t"
        ".word 0xfa200257\n\t"
        "vse16.v v4, (%[dst])\n\t"
        "fence rw, rw\n\t"
        : : [n]"r"(n),[src]"r"(input),[dst]"r"(camta_output) : "memory"
    );
}
/* Pure-RVV baseline for the same exp function and Q9.15 Horner semantics.
 * Region 1 coefficients are default; region 2 selected where x > -1.
 * x < -4 selects the constant result 10/2048 after the vector-wide cubic.
 * This is an optimized coefficient-selection strategy, NOT a true vector-wide
 * compute bypass for all-constant regions. Q5.11 conversion uses arithmetic
 * shifts matching the independently validated CAMTA model.
 */
static void rvv_eval(unsigned n) {
    const int32_t l=LQ, r=RQ;
    const int32_t a31=R1_A3,a21=R1_A2,a11=R1_A1,a01=R1_A0;
    const int32_t a32=R2_A3,a22=R2_A2,a12=R2_A1,a02=R2_A0;
    const int32_t saturated=R0_A0;
    __asm__ volatile (
        "vsetvli zero, %[n], e16, m1, ta, ma\n\t"
        "vle16.v v2, (%[src])\n\t"
        "vmv.v.x v6, %[a31]\n\t"
        "vmv.v.x v7, %[a21]\n\t"
        "vmv.v.x v8, %[a11]\n\t"
        "vmv.v.x v9, %[a01]\n\t"
        "vmsgt.vx v0, v2, %[r]\n\t"
        "vmerge.vxm v6, v6, %[a32], v0\n\t"
        "vmerge.vxm v7, v7, %[a22], v0\n\t"
        "vmerge.vxm v8, v8, %[a12], v0\n\t"
        "vmerge.vxm v9, v9, %[a02], v0\n\t"
        "vwadd.vx v10, v2, zero\n\t"
        "vwmul.vv v12, v6, v2\n\t"
        "vwadd.vx v14, v7, zero\n\t"
        "vwadd.vx v16, v8, zero\n\t"
        "vwadd.vx v18, v9, zero\n\t"
        "vsetvli zero, %[n], e32, m2, ta, ma\n\t"
        "vsra.vi v12, v12, 7\n\t"
        "vsll.vi v14, v14, 4\n\t"
        "vadd.vv v12, v12, v14\n\t"
        "vmul.vv v12, v12, v10\n\t"
        "vsra.vi v12, v12, 11\n\t"
        "vsll.vi v16, v16, 4\n\t"
        "vadd.vv v12, v12, v16\n\t"
        "vmul.vv v12, v12, v10\n\t"
        "vsra.vi v12, v12, 11\n\t"
        "vsll.vi v18, v18, 4\n\t"
        "vadd.vv v12, v12, v18\n\t"
        "vsetvli zero, %[n], e16, m1, ta, ma\n\t"
        "vnsra.wi v24, v12, 4\n\t"
        "vmslt.vx v0, v2, %[l]\n\t"
        "vmerge.vxm v24, v24, %[saturated], v0\n\t"
        "vse16.v v24, (%[dst])\n\t"
        "fence rw, rw\n\t"
        :
        : [n]"r"(n),[src]"r"(input),[dst]"r"(rvv_output),
          [l]"r"(l),[r]"r"(r),
          [a31]"r"(a31),[a21]"r"(a21),[a11]"r"(a11),[a01]"r"(a01),
          [a32]"r"(a32),[a22]"r"(a22),[a12]"r"(a12),[a02]"r"(a02),
          [saturated]"r"(saturated)
        : "memory"
    );
}
int main(void) {
    static const unsigned lengths[4] = {16u,64u,128u,256u};
    exp_case_done=0;
    exp_mismatch_index=0xffffffffu;
    for (unsigned k=0;k<4;++k) {
        const unsigned n=lengths[k];
        fill(n,k);
        uint64_t a=cycle();
        camta_eval(n);
        uint64_t b=cycle();
        exp_camta_cycles[k]=b-a;
        a=cycle();
        rvv_eval(n);
        b=cycle();
        exp_rvv_cycles[k]=b-a;
        for (unsigned i=0;i<n;++i) {
            int16_t y=camta_model(input[i]);
            if (camta_output[i]!=y || rvv_output[i]!=y) {
                exp_mismatch_index=(k<<16)|i;
                return (int)(k+1u);
            }
        }
        exp_case_done=k+1u;
    }
    return 0;
}
