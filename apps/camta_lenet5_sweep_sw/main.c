/* MQLeNet-5 Q6.10 software numerical port. NO RTL changes.
 * This checks software network accuracy. It does NOT execute VCAMTA.
 * Full functional equivalence to ap_fixed is not yet proven by layer traces.
 */
#include <stdint.h>
#include "generated.h"
#include "report_mode.h"
#ifndef LENET_REPORT_MODE
#define LENET_REPORT_MODE 0
#endif
#ifndef __riscv
#include <stdio.h>
#endif
static int16_t scratch0[3456],scratch1[3456];
static int16_t fc0[120],fc1[120];
volatile uint32_t lenet_finished, lenet_correct;
volatile uint8_t lenet_predictions[LENET_SAMPLES];
volatile uint64_t lenet_total_cycles;
volatile uint64_t lenet_tanh_cycles;
volatile uint64_t lenet_exp_cycles;
volatile uint64_t lenet_inference_cycles;
static inline int16_t wrap16(int64_t v){ return (int16_t)(uint16_t)v; }
static inline int16_t add16(int16_t a,int16_t b){return wrap16((int32_t)a+b);}
static inline int16_t mul6(int16_t a,int16_t b){return wrap16(((int32_t)a*b)>>10);}
static inline int32_t wrap24(int64_t x){uint32_t y=(uint32_t)x & 0xffffffu;return (y & 0x800000u)? (int32_t)(y-0x1000000u):(int32_t)y;}
static inline int16_t q5model(int16_t x,int exp_mode){
  /* Original MQLeNet activation profiles; coefficients stored Q5.11. */
  static const int16_t tc[3][4]={{-10,2202,-552,-76},{614,1416,-476,54},{2046,0,0,0}};
  static const int16_t ec[3][4]={{10,0,0,0},{1692,1252,336,32},{2048,2032,948,210}};
  const int16_t (*c)[4]=exp_mode?ec:tc;
  int32_t z=x;int neg=0;
  if(!exp_mode && z<0){z=-z;neg=1;}
  int r;
  if(exp_mode)r=(z<(-4*2048))?0:((z>(-2048))?2:1);
  else r=(z<2560)?0:((z>7168)?2:1);
  if((exp_mode && r==0)||(!exp_mode&&r==2))return wrap16((int32_t)c[r][0]*(neg?-1:1));
  int32_t acc=0;
  for(int d=3;d>=0;d--)acc=wrap24((((int64_t)acc*z)>>11)+(((int32_t)c[r][d])<<4));
  int16_t y=wrap16(acc>>4);
  return neg?wrap16(-(int32_t)y):y;
}
static inline uint64_t readcycle(void);
static void apply_tanh(int16_t *x,int n){uint64_t start=readcycle();for(int i=0;i<n;i++){
  int16_t in=wrap16((int32_t)x[i]*2);
  x[i]=wrap16(q5model(in,0)>>1);
}lenet_tanh_cycles+=readcycle()-start; }
static void conv(const int16_t*x,int H,int W,int CI,const int16_t*w,int CO,int16_t*out){
 int OH=H-4,OW=W-4;
 for(int oc=0;oc<CO;oc++)for(int y=0;y<OH;y++)for(int xx=0;xx<OW;xx++){
  int16_t sum=0;
  for(int ic=0;ic<CI;ic++)for(int ky=0;ky<5;ky++)for(int kx=0;kx<5;kx++){
   int ip=(ic*H+y+ky)*W+xx+kx;
   int wp=((oc*CI+ic)*5+ky)*5+kx;
   sum=add16(sum,mul6(x[ip],w[wp]));
  }
  out[(oc*OH+y)*OW+xx]=sum;
 }
}
static void bias(int16_t*x,const int16_t*b,int n,int spatial,int activate){
 for(int i=0;i<n;i++)x[i]=add16(x[i],b[i/spatial]);
 if(activate)apply_tanh(x,n);
}
static void pool(const int16_t*x,int H,int W,int C,int16_t*out){
 int OH=H/2,OW=W/2;
 for(int c=0;c<C;c++)for(int y=0;y<OH;y++)for(int xx=0;xx<OW;xx++){
  int16_t s=0;
  for(int ky=0;ky<2;ky++)for(int kx=0;kx<2;kx++)s=add16(s,x[(c*H+2*y+ky)*W+2*xx+kx]);
  out[(c*OH+y)*OW+xx]=mul6(s,256);
 }
}
static void dense(const int16_t*x,int n,const int16_t*w,int o,int16_t*out){
 for(int j=0;j<o;j++){
  int16_t s=0;
  for(int i=0;i<n;i++)s=add16(s,mul6(w[j*n+i],x[i]));
  out[j]=s;
 }
}
static int infer(const int16_t*im){
 conv(im,28,28,1,w0,6,scratch0);bias(scratch0,b0,3456,576,1);
 pool(scratch0,24,24,6,scratch1);
 conv(scratch1,12,12,6,w1,16,scratch0);bias(scratch0,b1,1024,64,1);
 pool(scratch0,8,8,16,scratch1);
 dense(scratch1,256,w2,120,fc0);bias(fc0,b2,120,1,1);
 dense(fc0,120,w3,84,fc1);bias(fc1,b3,84,1,1);
 dense(fc1,84,w4,10,fc0);bias(fc0,b4,10,1,0);
 int16_t max=fc0[0];for(int i=1;i<10;i++)if(fc0[i]>max)max=fc0[i];
 int16_t expv[10];
 uint64_t exp_start=readcycle();
 for(int i=0;i<10;i++){
  int16_t shifted=add16(fc0[i],wrap16(-(int32_t)max));
  if(shifted<(-8*1024))shifted=(-8*1024);
  if(shifted>0)shifted=0;
  expv[i]=wrap16(q5model(wrap16((int32_t)shifted*2),1)>>1);
  if(expv[i]<=0)expv[i]=1;
 }
 lenet_exp_cycles+=readcycle()-exp_start;
 int best=0;for(int i=1;i<10;i++)if(expv[i]>expv[best])best=i;
 return best;
}
static inline uint64_t readcycle(void){
#if defined(__riscv)
 uint64_t x;__asm__ volatile("rdcycle %0":"=r"(x)::"memory");return x;
#else
 return 0;
#endif
}
int main(void){
 int correct=0;uint64_t start=readcycle();
 for(int i=0;i<LENET_SAMPLES;i++){
  uint64_t image_start=readcycle();
  int pred=infer(images+i*784);
  lenet_inference_cycles+=readcycle()-image_start;
  lenet_predictions[i]=(uint8_t)pred;
  lenet_finished=(uint32_t)(i+1);
  correct+=(pred==expected_labels[i]);
#ifndef __riscv
  printf("sample %d: expected=%d predicted=%d\n",i,(int)expected_labels[i],pred);
#endif
 }
 lenet_correct=(uint32_t)correct;lenet_total_cycles=readcycle()-start;
#ifndef __riscv
 printf("HOST_PORT accuracy=%d/%d\n",correct,LENET_SAMPLES);
 return correct==LENET_SAMPLES?0:3;
#else
 /* Modes: 0=correct count, 1=average total inference cycles,
  * 2=average tanh cycles, 3=average exp cycles,
  * 4=average configuration cycles, 5=average VCAMTA cycles.
  * Each result is returned in the standard Ara tohost encoding. */
 uint64_t measurement=0;
 if(LENET_REPORT_MODE==0)measurement=(uint64_t)correct;
 if(LENET_REPORT_MODE==1)measurement=lenet_inference_cycles/LENET_SAMPLES;
 if(LENET_REPORT_MODE==2)measurement=lenet_tanh_cycles/LENET_SAMPLES;
 if(LENET_REPORT_MODE==3)measurement=lenet_exp_cycles/LENET_SAMPLES;
#if defined(LENET_HAS_CAMTA)
 if(LENET_REPORT_MODE==4)measurement=lenet_camta_cfg_cycles/LENET_SAMPLES;
 if(LENET_REPORT_MODE==5)measurement=lenet_camta_exec_cycles/LENET_SAMPLES;
#endif
 if(measurement>=0x7fffffffu)return 0x7ffffffe;
 return (int)(measurement+1); /* tohost decode */
#endif
}
