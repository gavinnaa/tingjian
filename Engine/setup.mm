#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <mach-o/loader.h>
#include <vector>
#include <string>
#include <fstream>
#include <cstring>
#include <stdexcept>
#include <libkern/OSByteOrder.h>

static NSString *sha(NSString *path) {
    NSFileHandle *f=[NSFileHandle fileHandleForReadingAtPath:path]; if(!f) throw std::runtime_error("无法读取豆包安装文件");
    CC_SHA256_CTX ctx;CC_SHA256_Init(&ctx);
    while(true){@autoreleasepool{NSData*d=[f readDataOfLength:1024*1024];if(!d.length)break;CC_SHA256_Update(&ctx,d.bytes,(CC_LONG)d.length);}}
    [f closeFile];unsigned char digest[32];CC_SHA256_Final(digest,&ctx);NSMutableString*s=[NSMutableString string];
    for(int i=0;i<32;i++)[s appendFormat:@"%02x",digest[i]];return s;
}
static void copy(NSString*a,NSString*b){NSError*e=nil;if(![[NSFileManager defaultManager]copyItemAtPath:a toPath:b error:&e])throw std::runtime_error(e.localizedDescription.UTF8String);}
int main(int argc,char**argv){@autoreleasepool{try{
    if(argc!=4)throw std::runtime_error("用法：setup 豆包.app 模型文件 缓存目录");
    NSString*app=@(argv[1]);NSString*model=@(argv[2]);NSString*dest=@(argv[3]);
    NSString*binary=[app stringByAppendingPathComponent:@"Contents/MacOS/DoubaoIme"];
    if(![sha(binary)isEqual:@"1debadcc0d34b97363d92f52a1389ddef170c72d75c501d256057f821a334a78"])throw std::runtime_error("当前豆包输入法版本尚未适配。此版本支持已验证的 1.1.2 安装，请保留原安装后再更新。");
    printf("STATUS 正在校验本地语音模型…\n");fflush(stdout);
    if(![sha(model)isEqual:@"b9dc01cefd64d493a6dfdb326bd7ed83082ed0e441000fe28096b5d2def2a4fc"])throw std::runtime_error("当前离线模型尚未适配。需要已验证的 acllm_pro_model_mac 1.5 模型。");
    NSError*error=nil;[[NSFileManager defaultManager]createDirectoryAtPath:dest withIntermediateDirectories:YES attributes:nil error:&error];
    if(error)throw std::runtime_error(error.localizedDescription.UTF8String);
    NSData*fat=[NSData dataWithContentsOfFile:binary];const uint8_t*src=(const uint8_t*)fat.bytes;size_t off=0,len=0;
    uint32_t count=OSReadBigInt32(src,4);
    for(uint32_t i=0;i<count;i++){size_t a=8+20*i;if(OSReadBigInt32(src,a)==CPU_TYPE_ARM64){off=OSReadBigInt32(src,a+8);len=OSReadBigInt32(src,a+12);}}
    if(!len||off+len>fat.length)throw std::runtime_error("安装包中没有兼容的 Apple Silicon 引擎");
    std::vector<uint8_t>b(src+off,src+off+len);auto*h=(mach_header_64*)b.data();size_t pos=32;std::vector<uint8_t>cmds;
    for(uint32_t i=0;i<h->ncmds;i++){
        auto*c=(load_command*)(b.data()+pos);uint32_t kind=c->cmd,size=c->cmdsize;
        std::vector<uint8_t>cmd(b.begin()+pos,b.begin()+pos+size);pos+=size;
        if(kind==LC_LOAD_DYLINKER||kind==LC_MAIN||kind==LC_CODE_SIGNATURE)continue;
        if(kind==LC_SEGMENT_64){auto*s=(segment_command_64*)cmd.data();if(!strcmp(s->segname,"__PAGEZERO")){memset(s->segname,0,16);strcpy(s->segname,"__EMPTY");s->vmaddr=0x100000000;s->vmsize=0;}}
        if(kind==LC_LOAD_DYLIB&&std::string((char*)cmd.data()+24).find("libDoubaoImeDylib.dylib")!=std::string::npos){memset(cmd.data()+24,0,size-24);strcpy((char*)cmd.data()+24,"@loader_path/helper.dylib");}
        cmds.insert(cmds.end(),cmd.begin(),cmd.end());
    }
    memset(b.data()+32,0,h->sizeofcmds);memcpy(b.data()+32,cmds.data(),cmds.size());h->filetype=MH_BUNDLE;h->ncmds=0;
    for(size_t i=0;i<cmds.size();){h->ncmds++;i+=((load_command*)(cmds.data()+i))->cmdsize;}
    h->sizeofcmds=(uint32_t)cmds.size();h->flags&=~MH_PIE;
    // Only the already hash-verified build is adapted; original installation stays untouched.
    for(size_t addr:{0x3b9ed8,0x3cbe84,0x3cbfb8}){uint32_t ret=0xd65f03c0;memcpy(b.data()+addr,&ret,4);}
    NSString*runtime=[dest stringByAppendingPathComponent:@"runtime.bundle"];
    if(![[NSData dataWithBytes:b.data() length:b.size()]writeToFile:runtime atomically:YES])throw std::runtime_error("引擎缓存写入失败");
    printf("STATUS 正在准备本地运行环境…\n");fflush(stdout);
    copy([app stringByAppendingPathComponent:@"Contents/Frameworks"],[dest stringByAppendingPathComponent:@"Frameworks"]);
    NSString*helper=[[[NSBundle mainBundle]executablePath]stringByDeletingLastPathComponent];
    copy([helper stringByAppendingPathComponent:@"helper.dylib"],[dest stringByAppendingPathComponent:@"helper.dylib"]);
    NSTask*sign=[NSTask new];sign.executableURL=[NSURL fileURLWithPath:@"/usr/bin/codesign"];sign.arguments=@[@"-f",@"-s",@"-",runtime];[sign launchAndReturnError:&error];[sign waitUntilExit];if(error||sign.terminationStatus)throw std::runtime_error("本地引擎签名失败");
    struct Entry{const char*name;uint64_t offset,size;};
    Entry entries[]={
        {"config.yaml",343,9622},{"asr/feature_extractor/cmvn.txt",9965,1584},{"asr/feature_extractor/fbank.conf",11549,89},
        {"asr/models/nonstream.packed",11638,1150638349},{"asr/models/stream.packed",1150649987,335218766},
        {"vad/encoder/vad_v4.pth.pthlite",1485868753,1155064}};
    uint64_t headsize=21;for(auto&e:entries)headsize+=strlen(e.name)+25;uint64_t cursor=headsize;
    std::ifstream in(model.UTF8String,std::ios::binary);std::ofstream out([[dest stringByAppendingPathComponent:@"plain.model"]UTF8String],std::ios::binary);
    auto write=[&](auto v){out.write((char*)&v,sizeof(v));};out.write("FLUTE",5);write(uint32_t(1));write(headsize);write(uint32_t(6));
    for(auto&e:entries){out.write(e.name,strlen(e.name)+1);write(cursor);write(e.size);write(e.size);cursor+=e.size;}
    std::vector<char>chunk(1048576);const char*key="symphony";
    for(auto&e:entries){in.seekg(e.offset);for(uint64_t i=0;i<e.size;i+=chunk.size()){
        size_t n=std::min(uint64_t(chunk.size()),e.size-i);in.read(chunk.data(),n);if(size_t(in.gcount())!=n)throw std::runtime_error("模型读取不完整");
        for(size_t j=0;j<n;j++)chunk[j]^=key[(i+j)%8]^uint8_t(i+j);out.write(chunk.data(),n);
    }}
    out.close();if(!out)throw std::runtime_error("模型缓存写入失败，请检查磁盘空间");
    [@"tingjian-engine-1" writeToFile:[dest stringByAppendingPathComponent:@"ready.txt"] atomically:YES encoding:NSUTF8StringEncoding error:&error];
    if(error)throw std::runtime_error("缓存状态写入失败");printf("STATUS 本地引擎已就绪\n");return 0;
}catch(const std::exception&e){fprintf(stderr,"%s\n",e.what());return 1;}}}
