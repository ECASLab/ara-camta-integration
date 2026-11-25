/* Stage 1: original MNIST/LeNet-5 topology, scalar float32 reference on Ara.
 * This is intentionally NOT the final Q6.10 or CAMTA comparison.
 * No RTL changes. Input N=28, channels in last dimension, weights OIHW
 * hypothesis inferred from parameter filenames, checked against labels.
 */
#include <stdint.h>
#include <math.h>
#include "generated.h"

static float buf0[24*24*6];
static float buf1[12*12*6];
static float buf2[8*8*16];
static float buf3[4*4*16];
static float fc0[120],fc1[84],fc2[10];
volatile uint32_t lenet_correct, lenet_finished, lenet_predictions[LENET_SAMPLES];
volatile uint64_t lenet_cycles;

static inline float bits_to_float(uint32_t x) {
  union { uint32_t i; float f; } b; b.i=x; return b.f;
}
static inline uint64_t cycles(void) {
#if defined(__riscv)
  uint64_t x; __asm__ volatile("rdcycle %0":"=r"(x)::"memory"); return x;
#else
  return 0;
#endif
}
/* Weights are assumed filter-major, input-channel-major, row, col. */
static void conv(const uint32_t* x, int H,int W,int Cin,
                 const uint32_t* ww,const uint32_t* bb,int Cout,float *out){
  const int oh=H-4, ow=W-4;
  for(int oy=0;oy<oh;oy++)for(int ox=0;ox<ow;ox++)for(int oc=0;oc<Cout;oc++){
    float z=bits_to_float(bb[oc]);
    for(int ic=0;ic<Cin;ic++)for(int ky=0;ky<5;ky++)for(int kx=0;kx<5;kx++){
      const int wi=(((oc*Cin+ic)*5+ky)*5+kx);
      const int xi=(((oy+ky)*W+(ox+kx))*Cin+ic);
      z+=bits_to_float(x[xi])*bits_to_float(ww[wi]);
    }
    out[(oy*ow+ox)*Cout+oc]=tanhf(z);
  }
}
static void conv_from_float(const float* x, int H,int W,int Cin,
                            const uint32_t* ww,const uint32_t* bb,int Cout,float *out){
  const int oh=H-4, ow=W-4;
  for(int oy=0;oy<oh;oy++)for(int ox=0;ox<ow;ox++)for(int oc=0;oc<Cout;oc++){
    float z=bits_to_float(bb[oc]);
    for(int ic=0;ic<Cin;ic++)for(int ky=0;ky<5;ky++)for(int kx=0;kx<5;kx++){
      const int wi=(((oc*Cin+ic)*5+ky)*5+kx);
      const int xi=(((oy+ky)*W+(ox+kx))*Cin+ic);
      z+=x[xi]*bits_to_float(ww[wi]);
    }
    out[(oy*ow+ox)*Cout+oc]=tanhf(z);
  }
}
static void pool(const float *x,int H,int W,int C,float *out){
  for(int y=0;y<H/2;y++)for(int z=0;z<W/2;z++)for(int c=0;c<C;c++){
    float s=0;
    for(int dy=0;dy<2;dy++)for(int dx=0;dx<2;dx++)
       s+=x[((2*y+dy)*W+2*z+dx)*C+c];
    out[(y*(W/2)+z)*C+c]=s*0.25f;
  }
}
static void dense(const float *x,int Nin,int Nout,const uint32_t *w,
                  const uint32_t *b,float* out,int activate){
  for(int o=0;o<Nout;o++){
    float z=bits_to_float(b[o]);
    for(int i=0;i<Nin;i++)z+=x[i]*bits_to_float(w[o*Nin+i]);
    out[o]=activate?tanhf(z):z;
  }
}
static int inference(const uint32_t *image){
  conv(image,28,28,1,w0,b0,6,buf0);
  pool(buf0,24,24,6,buf1);
  conv_from_float(buf1,12,12,6,w1,b1,16,buf2);
  pool(buf2,8,8,16,buf3);
  dense(buf3,256,120,w2,b2,fc0,1);
  dense(fc0,120,84,w3,b3,fc1,1);
  dense(fc1,84,10,w4,b4,fc2,0);
  /* Softmax has the same argmax as logits, absent NaNs. Actual exp will
   * be evaluated and measured when nonlinear backends are introduced. */
  int best=0;
  for(int k=1;k<10;k++)if(fc2[k]>fc2[best])best=k;
  return best;
}
int main(void){
  uint64_t t0=cycles();
  int correct=0;
  for(int i=0;i<LENET_SAMPLES;i++){
    int p=inference(images+784*i);
    lenet_predictions[i]=(uint32_t)p;
    correct+=(p==expected_labels[i]);
    lenet_finished=(uint32_t)(i+1);
  }
  lenet_correct=(uint32_t)correct;
  lenet_cycles=cycles()-t0;
  /* Return number of correct predictions + 1; Verilator's tohost exposes it.
   * This lets the host runner extract accuracy without UART support. */
  return correct+1;
}
