#include <stdint.h>
#include <stddef.h>

/* Fully-vectorized RVV three-region tanh-like benchmark.
 * NOT the thesis-fitted tanh configuration. Compare architectures only
 * after replacing these coefficients with the thesis configuration.
 * Q5.11, symmetry ODD, 16-bit samples, SEW16/LMUL1, vl multiple of 16.
 */
#define MAX_VL 256u
#define CAMTA_WORD 0xfa200257u
#define LEFT_Q 1536   /* 0.75 */
#define RIGHT_Q 4096  /* 2.0  */
#define R0_A1 1802
#define R0_A0 0
#define R1_A1 538
#define R1_A0 897
#define R2_A1 0
#define R2_A0 1975

static int16_t in[MAX_VL] __attribute__((aligned(64)));
static int16_t out_camta[MAX_VL] __attribute__((aligned(64)));
static int16_t out_rvv[MAX_VL] __attribute__((aligned(64)));

/* Both timers include vector load, execution, output store and fence.
 * Inputs are prepared outside both timed regions.
 * Preserve cycle counters in ELF RAM for extraction.
 * They do not display through printf: Ara's bare-metal runtime has no
 * semihosting _fstat, and printf causes an ECALL trap.
 */
volatile uint64_t tanh_camta_cycles[4];
volatile uint64_t tanh_rvv_cycles[4]; /* new FULL-VECTOR RVV cycles */
volatile uint32_t tanh_case_done;
volatile uint32_t tanh_mismatch_index;

static inline uint64_t cycles(void) {
    uint64_t r;
    __asm__ volatile("rdcycle %0" : "=r"(r) :: "memory");
    return r;
}

/* Inputs chosen to include negative/positive, all three regions, thresholds.
 * Avoid -32768 (absolute-value overflow) and large magnitudes.
 */
static const int16_t samples[32] = {
    -7168,-6144,-5120,-4608,-4096,-3584,-3072,-2560,
    -2048,-1792,-1536,-1280,-1024,-768,-512,-256,
    0,256,512,768,1024,1280,1536,1792,
    2048,2560,3072,3584,4096,4608,5120,7168
};

static int16_t expected_one(int16_t original) {
    int32_t x = original;
    int32_t neg = x < 0;
    int32_t m = neg ? -x : x;
    int32_t a1, a0;
    if (m < LEFT_Q)       { a1 = R0_A1; a0 = R0_A0; }
    else if (m > RIGHT_Q) { a1 = R2_A1; a0 = R2_A0; }
    else                  { a1 = R1_A1; a0 = R1_A0; }
    /* Degree-1 CAMTA: MAC2 forms a1 in Q9.15, MAC1 multiplies x,
     * shifts by 11, adds a0 shifted by 4, then shifts by 4.
     * For the chosen coefficients and domain, no 24-bit wrap occurs.
     */
    int32_t acc = ((a1 << 4) * m) >> 11;
    acc += a0 << 4;
    int16_t result = (int16_t)(acc >> 4);
    return neg ? (int16_t)(-result) : result;
}

static void prepare(unsigned n, unsigned seed) {
    for (unsigned i=0;i<n;i++) {
        int16_t x = samples[(i*7u + seed*3u) & 31u];
        in[i] = x;
        out_camta[i] = (int16_t)0x5555;
        out_rvv[i] = (int16_t)0x5555;
    }
}

static void camta_eval(unsigned vl) {
    __asm__ volatile (
        "vsetvli zero, %[vl], e16, m1, ta, ma\n\t"
        "vle16.v v2, (%[src])\n\t"
        ".word 0xfa200257\n\t"
        "vse16.v v4, (%[dst])\n\t"
        "fence rw, rw\n\t"
        : : [vl]"r"(vl),[src]"r"(in),[dst]"r"(out_camta) : "memory"
    );
}

/* RVV baseline: ALL per-element work done in vector instructions.
 * Magnitude from original data; per-element three-region selection;
 * widening 16x16 multiply; arithmetic narrowing Q5.11 shift; add offset;
 * odd symmetry reconstruction.  Identical provisional degree-1 profile.
 * Vector instructions operate on 16/64/128/256 elements, VLEN=4096.
 * vmerge.vxm chooses a scalar coefficient into each selected element.
 */
static void rvv_eval(unsigned vl) {
    const int32_t l = LEFT_Q, r = RIGHT_Q;
    const int32_t mid_s = R1_A1, mid_o = R1_A0;
    const int32_t left_s = R0_A1, left_o = R0_A0;
    const int32_t right_s = R2_A1, right_o = R2_A0;
    __asm__ volatile (
        "vsetvli zero, %[vl], e16, m1, ta, ma\n\t"
        "vle16.v v2, (%[src])\n\t"
        /* v4 = abs(v2), avoiding -32768 by test-domain constraint */
        "vmv.v.v v4, v2\n\t"
        "vmslt.vx v0, v2, zero\n\t"
        "vrsub.vx v4, v4, zero, v0.t\n\t"
        /* Middle region default */
        "vmv.v.x v6, %[ms]\n\t"
        "vmv.v.x v7, %[mo]\n\t"
        /* Strictly below LEFT: region zero */
        "vmslt.vx v0, v4, %[left]\n\t"
        "vmerge.vxm v6, v6, %[ls], v0\n\t"
        "vmerge.vxm v7, v7, %[lo], v0\n\t"
        /* Strictly above RIGHT: region two */
        "vmsle.vx v0, v4, %[right]\n\t"
        "vmnot.m v0, v0\n\t"
        "vmerge.vxm v6, v6, %[rs], v0\n\t"
        "vmerge.vxm v7, v7, %[ro], v0\n\t"
        /* For positive slopes and tested magnitudes, (a1*m)>>11 + a0
         * equals CAMTA Q9.15 degree-1 Horner result after final shift.
         */
        "vwmul.vv v8, v4, v6\n\t"
        "vnsra.wi v10, v8, 11\n\t"
        "vadd.vv v10, v10, v7\n\t"
        /* Restore odd symmetry from original signed input */
        "vmslt.vx v0, v2, zero\n\t"
        "vrsub.vx v10, v10, zero, v0.t\n\t"
        "vse16.v v10, (%[dst])\n\t"
        "fence rw, rw\n\t"
        :
        : [vl]"r"(vl), [src]"r"(in), [dst]"r"(out_rvv),
          [left]"r"(l), [right]"r"(r),
          [ms]"r"(mid_s), [mo]"r"(mid_o),
          [ls]"r"(left_s), [lo]"r"(left_o),
          [rs]"r"(right_s), [ro]"r"(right_o)
        : "memory"
    );
}

int main(void) {
    static const unsigned lens[4] = {16u,64u,128u,256u};
    tanh_case_done=0;
    tanh_mismatch_index=0xffffffffu;
    for (unsigned k=0;k<4;k++) {
        const unsigned vl=lens[k];
        prepare(vl,k);
        uint64_t t0=cycles();
        camta_eval(vl);
        uint64_t t1=cycles();
        tanh_camta_cycles[k] = t1-t0;
        t0=cycles();
        rvv_eval(vl);
        t1=cycles();
        tanh_rvv_cycles[k] = t1-t0;
        for (unsigned i=0;i<vl;i++) {
            int16_t exp=expected_one(in[i]);
            if (out_camta[i]!=exp || out_rvv[i]!=exp || out_camta[i]!=out_rvv[i]) {
                tanh_mismatch_index=(k<<16)|i;
                return (int)(k+1);
            }
        }
        tanh_case_done=k+1u;
    }
    return 0;
}
