// Host test for the shortcut functions in fex-fast-imports.patch (x86-64, runs under Rosetta).
// clang++ -arch x86_64 -std=c++20 -I ../vendor/madeira-src/FEX/Source/Windows/ARM64EC fast-imports-test.cpp -o /tmp/t && /tmp/t
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include <sys/mman.h>
#include "IosFastImportsBlob.h"
#define MS __attribute__((ms_abi))
typedef void* (MS *copy_t)(void*, const void*, size_t);
typedef void* (MS *set_t)(void*, int, size_t);
typedef float (MS *trunc_t)(float);
typedef int (MS *fin_t)(double);
static int big_copy, big_set;
static MS void* real_move(void* d, const void* s, size_t n){ big_copy++; return memmove(d,s,n); }
static MS void* real_set(void* d, int c, size_t n){ big_set++; return memset(d,c,n); }
int main(void){
  unsigned char* p = (unsigned char*)mmap(0,4096,PROT_READ|PROT_WRITE,MAP_ANON|MAP_PRIVATE,-1,0);
  memcpy(p,kFastImportsBlob,sizeof kFastImportsBlob);
  *(void**)(p+kOff_slot_memcpy)=(void*)real_move; *(void**)(p+kOff_slot_memmove)=(void*)real_move; *(void**)(p+kOff_slot_memset)=(void*)real_set;
  if(mprotect(p,4096,PROT_READ|PROT_EXEC)) return perror("mprotect"),1;
  static unsigned char a[1024], b[1024]; long cases=0, bad=0;
  for(int f=0;f<2;f++){ copy_t cp=(copy_t)(p+(f?kOff_s_memmove:kOff_s_memcpy));
    for(size_t n=0;n<=200;n++) for(int so=0;so<80;so++) for(int doff=0;doff<80;doff+=1){
      for(int i=0;i<512;i++) a[i]=b[i]=(unsigned char)(i*7+n);
      void* r=cp(a+100+doff,a+100+so,n); memmove(b+100+doff,b+100+so,n); cases++;
      if(r!=a+100+doff || memcmp(a,b,512)) { if(bad++<5) printf("copy bad n=%zu so=%d do=%d\n",n,so,doff); } } }
  set_t st=(set_t)(p+kOff_s_memset);
  int vals[]={0,1,0x7f,0x80,0xff,0x1234,-1};
  for(size_t n=0;n<=200;n++) for(int o=0;o<32;o++) for(int v=0;v<7;v++){
    for(int i=0;i<512;i++) a[i]=b[i]=(unsigned char)(i*3);
    void* r=st(a+64+o,vals[v],n); memset(b+64+o,vals[v],n); cases++;
    if(r!=a+64+o || memcmp(a,b,512)) { if(bad++<10) printf("set bad n=%zu o=%d v=%d\n",n,o,vals[v]); } }
  trunc_t tr=(trunc_t)(p+kOff_s_truncf); fin_t fi=(fin_t)(p+kOff_s_finite);
  float fs[]={0.0f,-0.0f,0.5f,-0.5f,1.9f,-1.9f,1e30f,-1e30f,INFINITY,-INFINITY,NAN,123456.789f};
  for(int i=0;i<12;i++){ float g=tr(fs[i]), w=truncf(fs[i]); cases++; if(memcmp(&g,&w,4) && !(isnan(g)&&isnan(w))) { bad++; printf("truncf %f %f\n",fs[i],g); } }
  double ds[]={0.0,-0.0,1.0,-1.0,1e308,-1e308,INFINITY,-INFINITY,NAN,-NAN,4e-320};
  for(int i=0;i<11;i++){ cases++; if((fi(ds[i])!=0) != (isfinite(ds[i])!=0)) { bad++; printf("finite %g -> %d\n",ds[i],fi(ds[i])); } }
  printf("cases=%ld bad=%ld forwarded_copy=%d forwarded_set=%d\n",cases,bad,big_copy,big_set);
  return bad!=0;
}
