#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <string>
#include <vector>
#include <fstream>
#include <cstring>
#include <chrono>
#include <unistd.h>
#include <signal.h>
#include <execinfo.h>
static void probe_crash(int sig){void*b[40];int n=backtrace(b,40);backtrace_symbols_fd(b,n,2);_exit(128+sig);}
int main(int argc,char**argv){@autoreleasepool{
 if(argc!=4){fprintf(stderr,"usage: run runtime.bundle plain.model audio.pcm\n");return 64;}
 setbuf(stdout,NULL);setbuf(stderr,NULL);signal(SIGSEGV,probe_crash);signal(SIGABRT,probe_crash);
 auto load_begin=std::chrono::steady_clock::now();
 void*h=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL);if(!h){fprintf(stderr,"%s\n",dlerror());return 1;}
 Class c=NSClassFromString(@"SAMICore"); Dl_info info;dladdr((void*)class_getMethodImplementation(c,sel_registerName("destroy")),&info);auto base=(uintptr_t)info.dli_fbase;
 fprintf(stderr,"loaded base=%p\n",(void*)base);
 void*manager=calloc(1,256);
 ((void*(*)(void*))(base+0x498504))(manager);
 fprintf(stderr,"manager constructed\n");
 std::string path=argv[2];
 int ret=((int(*)(void*,const std::string&))(base+0x498c24))(manager,path);
 fprintf(stderr,"model load ret=%d\n",ret);
 if(ret) _exit(2);
 void*executor=((void*(*)(void*))(base+0x498fcc))(manager);
 void*asr=calloc(1,80);((void*(*)(void*,void*))(base+0x4979dc))(asr,executor);
 if(!executor){fprintf(stderr,"no executor\n");_exit(2);}
 int init=((int(*)(void*))(base+0x497aa8))(asr);std::string context="";
 int start=((int(*)(void*,const std::string&))(base+0x497aec))(asr,context);
 fprintf(stderr,"asr init=%d start=%d\n",init,start);if(init||start)_exit(2);
 fprintf(stderr,"load seconds=%.3f\n",std::chrono::duration<double>(std::chrono::steady_clock::now()-load_begin).count());
 auto begin=std::chrono::steady_clock::now();
 auto feed=(int(*)(void*,const std::string&,bool))(base+0x497e04);
 auto get=(std::vector<std::string>(*)(void*,int*))(base+0x497f90);
 auto emit=[&](const char*prefix){int err=0;auto out=get(asr,&err);if(err){fprintf(stderr,"get result error %d\n",err);_exit(4);}for(auto&t:out)if(!t.empty())printf("%s %s\n",prefix,t.c_str());};
 if(std::string(argv[3])=="--stdin"){
  printf("READY\n");
  char buffer[3200];size_t count=0,total=0;
  while((count=fread(buffer,1,sizeof(buffer),stdin))>0){
   if(count%2){fprintf(stderr,"unaligned PCM input\n");_exit(3);}
   std::string chunk(buffer,count);ret=feed(asr,chunk,false);if(ret)_exit(4);emit("RESULT");total+=count;
   if(total%32000==0)printf("PROGRESS %.3f\n",total/32000.0);
  }
 }else{
  std::ifstream audio(argv[3],std::ios::binary);std::string pcm((std::istreambuf_iterator<char>(audio)),{});
  if(pcm.size()>12 && pcm.substr(0,4)=="RIFF" && pcm.substr(8,4)=="WAVE"){
   size_t pos=12;bool found=false;
   while(pos+8<=pcm.size()){uint32_t size=0;memcpy(&size,pcm.data()+pos+4,4);if(pcm.substr(pos,4)=="data"){pcm=pcm.substr(pos+8,std::min(size_t(size),pcm.size()-pos-8));found=true;break;}pos+=8+size+(size%2);}
   if(!found)_exit(3);
  }
  if(pcm.empty())_exit(3);
  for(size_t i=0;i<pcm.size();i+=3200){if(i%32000==0)printf("PROGRESS %.3f\n",i/32000.0);std::string chunk=pcm.substr(i,3200);ret=feed(asr,chunk,false);if(ret)_exit(4);emit("RESULT");}
 }
 std::string empty;ret=feed(asr,empty,true);fprintf(stderr,"finish=%d\n",ret);if(ret)_exit(4);
 for(int i=0;i<1;i++){int err=0;auto out=get(asr,&err);for(auto &t:out)if(!t.empty())printf("FINAL %s\n",t.c_str());}
 fprintf(stderr,"inference seconds=%.3f\n",std::chrono::duration<double>(std::chrono::steady_clock::now()-begin).count());
 _exit(0);
}return 0;}
