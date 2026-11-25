// Host-only, dependency-free numerical port for MQLeNet-5.
// Derived from original kernels: channel-major, OIHW, OI, Q6.10 arithmetic.
// This is a validation stage, not an Ara RTL execution or bit-exact CAMTA proof.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>
using V=std::vector<int16_t>;
static int16_t wrap(int64_t n){return (int16_t)(uint16_t)n;}
static int32_t wrap24(int64_t n){n &= 0xffffff; if(n&0x800000)n-=0x1000000; return (int32_t)n;}
static int16_t from_float(float x,int frac){return wrap((int64_t)std::floor(std::ldexp((double)x,frac)));}
static inline int16_t add(int16_t a,int16_t b){return wrap((int32_t)a+b);}
static inline int16_t mul(int16_t a,int16_t b){return wrap(((int32_t)a*b)>>10);}
static std::vector<float> readfloats(const std::string& path,size_t n){
 std::ifstream f(path,std::ios::binary);if(!f)throw std::runtime_error("Cannot open "+path);
 std::vector<float> x(n); f.read((char*)x.data(),n*4); if((size_t)f.gcount()!=n*4) throw std::runtime_error("Short file "+path);return x;
}
static V loadq(const std::string& dir,const char* file,size_t n){auto ff=readfloats(dir+"/"+file,n); V q(n);for(size_t i=0;i<n;i++)q[i]=from_float(ff[i],10);return q;}
struct Prof {int16_t left,right; int deg[3]; int mode[3]; int16_t c[3][4]; bool odd;};
static int16_t q5(double f){return from_float((float)f,11);}
static Prof tanhprof(){Prof p{};p.left=q5(1.25);p.right=q5(3.5);p.odd=true;
 p.deg[0]=3;p.deg[1]=3;p.deg[2]=0;p.mode[2]=1;
 double a[3][4]={{-0.0048828125,1.0751953125,-0.26953125,-0.037109375},
 {0.2998046875,0.69140625,-0.232421875,0.0263671875},
 {0.9990234375,0,0,0}};
 for(int i=0;i<3;i++){for(int j=0;j<4;j++)p.c[i][j]=q5(a[i][j]);}
 return p;}
static Prof expprof(){Prof p{};p.left=q5(-4.0);p.right=q5(-1.0);
 p.deg[0]=0;p.deg[1]=3;p.deg[2]=3;p.mode[0]=1;
 double a[3][4]={{0.0048828125,0,0,0},
 {0.826171875,0.611328125,0.1640625,0.015625},
 {1.0,0.9921875,0.462890625,0.1025390625}};
 for(int i=0;i<3;i++){for(int j=0;j<4;j++)p.c[i][j]=q5(a[i][j]);}
 return p;}
static int16_t camta_model_q5(int16_t x,const Prof&p){
 bool neg=x<0;int16_t z=p.odd&&neg?wrap(-(int32_t)x):x;
 int r=z<p.left?0:(z>p.right?2:1);
 int16_t y=0;
 if(p.mode[r]==1)y=p.c[r][0];
 else {
   int32_t acc=0;
   for(int d=p.deg[r];d>=0;d--){
     // acc is Q9.15 (24-bit), x is Q5.11, coeff in Q5.11.
     // The HLS accumulator rounds/truncates at each Horner stage.
     acc=wrap24((((int64_t)acc*z)>>11)+(((int32_t)p.c[r][d])<<4));
   }
   y=wrap(acc>>4);
 }
 if(p.odd&&neg)y=wrap(-(int32_t)y);
 return y;
}
static void tanh_inplace(V& x){static Prof p=tanhprof();for(auto&z:x){
 // Q6.10 to Q5.11 and back. Conversion may overflow, as in original C-model.
 int16_t i=wrap((int32_t)z*2);z=wrap(camta_model_q5(i,p)>>1);
}}
static V conv(const V& x,int H,int W,int CI,const V& w,int CO){
 int OH=H-4,OW=W-4;V out((size_t)CO*OH*OW);
 for(int m=0;m<CO;m++)for(int y=0;y<OH;y++)for(int xx=0;xx<OW;xx++){
  int16_t val=0;
  for(int c=0;c<CI;c++)for(int ky=0;ky<5;ky++)for(int kx=0;kx<5;kx++){
   int ip=(c*H+y+ky)*W+xx+kx;
   int wp=((m*CI+c)*5+ky)*5+kx;
   val=add(mul(x[ip],w[wp]),val);
  }
  out[(m*OH+y)*OW+xx]=val;
 }
 return out;
}
static void bias(V& x,const V&b,int spatial,bool activate){
 for(size_t i=0;i<x.size();i++)x[i]=add(x[i],b[i/spatial]);
 if(activate)tanh_inplace(x);
}
static V pool(const V&x,int H,int W,int C){int OH=H/2,OW=W/2;V out(C*OH*OW);
 for(int c=0;c<C;c++)for(int y=0;y<OH;y++)for(int xx=0;xx<OW;xx++){
  int16_t s=0;for(int ky=0;ky<2;ky++)for(int kx=0;kx<2;kx++)s=add(x[(c*H+2*y+ky)*W+2*xx+kx],s);
  out[(c*OH+y)*OW+xx]=mul(s,256); // 0.25 encoded Q6.10
 }return out;}
static V dense(const V&x,const V&w,int outputs){int I=(int)x.size();V out(outputs);
 for(int j=0;j<outputs;j++){int16_t s=0;for(int i=0;i<I;i++)s=add(s,mul(w[j*I+i],x[i]));out[j]=s;}return out;}
static uint32_t fnv(const V&x){uint32_t h=2166136261u;for(auto v:x){uint16_t u=(uint16_t)v;h=(h^(u&255))*16777619u;h=(h^(u>>8))*16777619u;}return h;}
int main(int argc,char**argv){
 try{
 if(argc<4){std::cerr<<"Usage: "<<argv[0]<<" WEIGHTS_DIR MNIST_TEST_DIR NUM_SAMPLES [--trace]\n";return 2;}
 std::string wd=argv[1],td=argv[2];int n=std::stoi(argv[3]);bool trace=argc>4&&std::string(argv[4])=="--trace";
 if(n<1||n>10000)throw std::runtime_error("NUM_SAMPLES must be 1..10000");
 const char*files[]={"layer_0_conv_6-1-5-5.bin","layer_1_add_6-.bin","layer_2_conv_16-6-5-5.bin","layer_3_add_16-.bin","layer_4_dense_120-256.bin","layer_5_add_120-.bin","layer_6_dense_84-120.bin","layer_7_add_84-.bin","layer_8_dense_10-84.bin","layer_9_add_10-.bin"};
 const size_t sizes[]={150,6,2400,16,120*256,120,84*120,84,10*84,10};
 V w[10];for(int k=0;k<10;k++)w[k]=loadq(wd,files[k],sizes[k]);
 std::ifstream f(td+"/mnist-input-10000.bin",std::ios::binary);if(!f)throw std::runtime_error("Cannot read MNIST inputs");
 auto labels=readfloats(td+"/mnist-output-10000.bin",n);
 int correct=0;static Prof ep=expprof();
 for(int sample=0;sample<n;sample++){
  std::vector<float> in(784);f.read((char*)in.data(),in.size()*4);if(f.gcount()!=784*4)throw std::runtime_error("Input file truncated");
  V x(784);for(int i=0;i<784;i++)x[i]=from_float(in[i],10);
  auto step=[&](const char* name){if(trace)std::cout<<"  "<<name<<" len="<<x.size()<<" hash="<<std::hex<<fnv(x)<<std::dec<<" first="<<x[0]<<"\n";};
  x=conv(x,28,28,1,w[0],6);step("conv1");
  bias(x,w[1],24*24,true);step("tanh1");
  x=pool(x,24,24,6);step("pool1");
  x=conv(x,12,12,6,w[2],16);step("conv2");
  bias(x,w[3],8*8,true);step("tanh2");
  x=pool(x,8,8,16);step("pool2");
  x=dense(x,w[4],120);step("dense1");
  bias(x,w[5],1,true);step("tanh3");
  x=dense(x,w[6],84);step("dense2");
  bias(x,w[7],1,true);step("tanh4");
  x=dense(x,w[8],10);step("dense3");
  bias(x,w[9],1,false);step("logits");
  // CAMTA softmax exp operates on max-subtracted, clamped logits.
  // For classification, argmax of logits should generally agree with
  // argmax of a monotone exp, but explicitly calculate exp here.
  int16_t m=*std::max_element(x.begin(),x.end());V expout(10);
  for(int i=0;i<10;i++){
    int16_t shifted=add(x[i],wrap(-(int32_t)m));
    float sf=std::max(-8.0f,std::min(0.0f,shifted/1024.0f));
    auto z=camta_model_q5(q5(sf),ep);expout[i]=wrap(z>>1);
    if(expout[i]<=0)expout[i]=1;
  }
  int guess=(int)(std::max_element(expout.begin(),expout.end())-expout.begin());
  int expected=(int)labels[sample]; correct+=(guess==expected);
  std::cout<<"sample "<<sample<<": expected="<<expected<<" predicted="<<guess<<" logits_argmax="<<(std::max_element(x.begin(),x.end())-x.begin())<<"\n";
 }
 std::cout<<"HOST_FIXED_PORT accuracy="<<correct<<"/"<<n<<" ("<<std::fixed<<std::setprecision(2)<<100.0*correct/n<<"%)\n";
 return correct==n?0:3;
 }catch(const std::exception&e){std::cerr<<"ERROR: "<<e.what()<<"\n";return 2;}
}
