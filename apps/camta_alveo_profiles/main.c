#include <stdint.h>
/* Auto-generated from original Alveo MaxAE rank-1 config. */
#define CAMTA_CFG_V8 0xfe800057u
#define CAMTA_V2_TO_V4 0xfa200257u
#define FUNCTION_COUNT 5
#define SAMPLE_COUNT 16
static const uint64_t cfg[FUNCTION_COUNT][4] __attribute__((aligned(64))) = {
  /* gelu */ {0x0000000008000000ULL, 0x001bfeea0bc2fba0ULL, 0xff1903bf03e10001ULL, 0x000030db61cf3f43ULL},
  /* tanh */ {0x0000ffee00870703ULL, 0x009bfbe909a5fff0ULL, 0xff19feb2084afffdULL, 0x00001079e1249f80ULL},
  /* sigmoid */ {0x0000fffe001f0789ULL, 0x0008ff8e02310438ULL, 0xfff8ffc5021f03fdULL, 0x0000212492618f80ULL},
  /* swish */ {0x0000fff9086efe49ULL, 0x0000ffdf0977fba2ULL, 0xffa3024b03ea0002ULL, 0x0000312492924e80ULL},
  /* exp */ {0x027f02df087007f2ULL, 0x0152040108000801ULL, 0x00b5037c07cf07faULL, 0x00000fdb601e7fc0ULL},
};
static const int16_t input_cases[FUNCTION_COUNT][SAMPLE_COUNT] __attribute__((aligned(64))) = {
  /* gelu */ {-16384, 16384, 0, 3509, 3510, 3511, 7410, 7411, 7412, -6437, 5460, 11898, -8192, 8192, -1024, 1024},
  /* tanh */ {-8192, 8192, 0, 1949, 1950, 1951, 4680, 4681, 4682, -3121, 3316, 6436, -4096, 4096, -1024, 1024},
  /* sigmoid */ {-16384, 16384, 0, 4680, 4681, 4682, 9751, 9752, 9753, -5852, 7216, 13068, -8192, 8192, -1024, 1024},
  /* swish */ {-16384, 16384, 0, 4680, 4681, 4682, 10531, 10532, 10533, -5852, 7606, 13458, -8192, 8192, -1024, 1024},
  /* exp */ {-2048, 2048, 0, -587, -586, -585, 486, 487, 488, -1317, -50, 1268, -1024, 1024, -2027, -2007},
};
static int16_t outputs[FUNCTION_COUNT][SAMPLE_COUNT] __attribute__((aligned(64)));
volatile uint32_t hashes[FUNCTION_COUNT];
volatile int16_t observed[FUNCTION_COUNT][SAMPLE_COUNT];
volatile uint64_t cfg_cycles[FUNCTION_COUNT];
volatile uint64_t cfg_total_cycles[FUNCTION_COUNT];

static void configure(unsigned f) {
  uint64_t start_cfg, end_cfg, start_total;
  const uint64_t *p=cfg[f];
  __asm__ volatile (
    "csrr %2, cycle\n\t"
    "vsetivli zero, 4, e64, m1, ta, ma\n\t"
    "vle64.v v8, (%3)\n\t"
    "csrr %0, cycle\n\t"
    ".word 0xfe800057\n\t"
    "csrr %1, cycle\n\t"
    : "=&r"(start_cfg), "=&r"(end_cfg), "=&r"(start_total)
    : "r"(p) : "memory");
  cfg_cycles[f]=end_cfg-start_cfg;
  cfg_total_cycles[f]=end_cfg-start_total;
}
static void evaluate(unsigned f) {
  const int16_t *src = input_cases[f];
  int16_t *dst = outputs[f];
  __asm__ volatile (
    "vsetivli zero, 16, e16, m1, ta, ma\n\t"
    "vle16.v v2, (%0)\n\t"
    ".word 0xfa200257\n\t"
    "vse16.v v4, (%1)\n\t"
    "fence rw, rw\n\t"
    : : "r"(src), "r"(dst) : "memory");
}
int main(void) {
  for (unsigned f=0;f<FUNCTION_COUNT;++f) {
    configure(f);
    evaluate(f);
    uint32_t h=2166136261u;
    for (unsigned i=0;i<SAMPLE_COUNT;++i) {
      int16_t v=outputs[f][i];
      observed[f][i]=v;
      h=(h^(uint8_t)v)*16777619u;
      h=(h^(uint8_t)((uint16_t)v>>8))*16777619u;
    }
    hashes[f]=(h&0x7fffffffu)+1u;
  }
  return 0;
}
