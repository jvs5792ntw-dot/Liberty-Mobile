#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <sys/mman.h>
#import <unistd.h>
#import <os/proc.h>
#import <errno.h>
#import <string.h>
#import <sys/sysctl.h>
#import <sys/proc.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach/vm_map.h>
#import <signal.h>
#import <sys/ucontext.h>
static void trapFallback(int sig, siginfo_t *info, void *context) {
 ucontext_t *uc=(ucontext_t *)context;
 uint64_t pc=uc->uc_mcontext->__ss.__pc;
 if((pc&3)==0 && *(const uint32_t *)(uintptr_t)pc==0xd43e01a0u){uc->uc_mcontext->__ss.__pc+=4;uc->uc_mcontext->__ss.__x[0]=0;return;}
 signal(sig,SIG_DFL);
}
__attribute__((noinline,optnone)) static void *preparePage(void *addr,size_t len){
 register void *x0 __asm__("x0")=addr;
 register size_t x1 __asm__("x1")=len;
 __asm__ volatile("mov x16, #1\n brk #0xf00d" : "+r"(x0) : "r"(x1) : "x16","memory");
 return x0;
}
#import <Security/Security.h>
#import <libkern/OSCacheControl.h>
static BOOL runX86(const uint8_t *code,size_t size,uint32_t *result){
 uint32_t regs[8]={0}; size_t pc=0; BOOL zero=NO;
 for(unsigned steps=0;steps<10000 && pc<size;steps++){
   uint8_t op=code[pc++];
   if(op==0xc3){ *result=regs[0]; return YES; }
   if((op>=0xb8 && op<=0xbf)||op==0x05||op==0x2d||op==0x3d){
     if(size-pc<4) return NO;
     uint32_t imm=(uint32_t)code[pc]|((uint32_t)code[pc+1]<<8)|((uint32_t)code[pc+2]<<16)|((uint32_t)code[pc+3]<<24); pc+=4;
     if(op>=0xb8 && op<=0xbf) regs[op-0xb8]=imm;
     else if(op==0x05){regs[0]+=imm;zero=regs[0]==0;}
     else if(op==0x2d){regs[0]-=imm;zero=regs[0]==0;}
     else zero=regs[0]==imm;
   } else if(op>=0x48 && op<=0x4f){ unsigned reg=op-0x48; regs[reg]--; zero=regs[reg]==0; }
   else if(op==0x01 || op==0x89){
     if(pc>=size) return NO; uint8_t m=code[pc++]; if((m&0xc0)!=0xc0) return NO;
     unsigned src=(m>>3)&7,dst=m&7;
     if(op==0x89) regs[dst]=regs[src]; else {regs[dst]+=regs[src];zero=regs[dst]==0;}
   } else if(op==0x74||op==0x75||op==0xeb){
     if(pc>=size) return NO; int8_t delta=(int8_t)code[pc++];
     if(op==0xeb||(op==0x74&&zero)||(op==0x75&&!zero)){
       int64_t target=(int64_t)pc+delta; if(target<0||(uint64_t)target>=size) return NO; pc=(size_t)target;
     }
   } else return NO;
 }
 return NO;
}
@interface App : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property UITextView *log;
@end
@implementation App
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
 self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
 UIViewController *vc=[UIViewController new]; vc.view.backgroundColor=UIColor.systemBackgroundColor;
 UITextView *log=[UITextView new]; log.editable=NO; log.font=[UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightRegular]; log.translatesAutoresizingMaskIntoConstraints=NO;
 [vc.view addSubview:log]; [NSLayoutConstraint activateConstraints:@[[log.topAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.topAnchor constant:60],[log.bottomAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.bottomAnchor],[log.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor constant:16],[log.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor constant:-16]]];
 id<MTLDevice> gpu=MTLCreateSystemDefaultDevice();
 log.text=[NSString stringWithFormat:@"LIBERTY MOBILE 0.18\niOS %@\nRAM: %llu MiB\nMetal: %@\n",UIDevice.currentDevice.systemVersion,NSProcessInfo.processInfo.physicalMemory/1048576,gpu.name ?: @"Unavailable"];
 NSMutableString *report=[log.text mutableCopy];
 [report appendFormat:@"Available process memory: %zu MiB\n",os_proc_available_memory()/1048576];
 NSError *error=nil;
 id<MTLLibrary> lib=[gpu newLibraryWithSource:@"#include <metal_stdlib>\nusing namespace metal; kernel void probe(device uint *out [[buffer(0)]]) { out[0]=42; }" options:nil error:&error];
 id<MTLFunction> fn=[lib newFunctionWithName:@"probe"];
 id<MTLComputePipelineState> pipeline=fn?[gpu newComputePipelineStateWithFunction:fn error:&error]:nil;
 if(pipeline){
   id<MTLBuffer> b=[gpu newBufferWithLength:4 options:MTLResourceStorageModeShared];
   id<MTLCommandQueue> q=[gpu newCommandQueue];
   id<MTLCommandBuffer> cb=[q commandBuffer];
   id<MTLComputeCommandEncoder> enc=[cb computeCommandEncoder];
   if(b && enc){ [enc setComputePipelineState:pipeline]; [enc setBuffer:b offset:0 atIndex:0]; [enc dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(1,1,1)]; [enc endEncoding]; [cb commit]; [cb waitUntilCompleted]; [report appendFormat:@"Metal compute: %@\n",(cb.status==MTLCommandBufferStatusCompleted && *(uint32_t *)b.contents==42)?@"PASS":@"FAIL"]; }
   else [report appendString:@"Metal allocation failed\n"];
 } else [report appendFormat:@"Metal pipeline failed: %@\n",error];
 self.log=log;
 NSString *previous=[[NSUserDefaults standardUserDefaults] stringForKey:@"jitStage"];
 if(previous) [report appendFormat:@"Previous JIT stage: %@\n",previous];
 const uint8_t guest[]={0xb8,40,0,0,0,0x05,5,0,0,0,0x2d,3,0,0,0,0xc3};
 uint32_t result=0;
 BOOL ok=runX86(guest,sizeof(guest),&result);
 [report appendFormat:@"x86 interpreter arithmetic: %@ (%u, expected 42)\n",ok && result==42?@"PASS":@"FAIL",result];
 const uint8_t invalid[]={0xb8,1};
 [report appendFormat:@"x86 truncated instruction rejection: %@\n",!runX86(invalid,sizeof(invalid),&result)?@"PASS":@"FAIL"];
 const uint8_t loop[]={0xb8,0,0,0,0,0xb9,6,0,0,0,0xba,7,0,0,0,0x01,0xd0,0x49,0x75,0xfb,0xc3};
 result=0; ok=runX86(loop,sizeof(loop),&result);
 [report appendFormat:@"x86 register loop: %@ (%u, expected 42)\n",ok&&result==42?@"PASS":@"FAIL",result];
 const uint8_t compare[]={0xb8,42,0,0,0,0x3d,42,0,0,0,0x74,5,0xb8,0,0,0,0,0xc3};
 result=0; ok=runX86(compare,sizeof(compare),&result);
 [report appendFormat:@"x86 conditional branch: %@\n",ok&&result==42?@"PASS":@"FAIL"];
 const uint8_t infinite[]={0xeb,0xfe};
 [report appendFormat:@"x86 instruction budget: %@\n",!runX86(infinite,sizeof(infinite),&result)?@"PASS":@"FAIL"];
 [report appendString:@"JIT: waiting for manual test\n"];
 log.text=report;
 UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
 [button setTitle:@"Enable JIT (StikDebug)" forState:UIControlStateNormal];
 [button addTarget:self action:@selector(enableJIT) forControlEvents:UIControlEventTouchUpInside];
 button.translatesAutoresizingMaskIntoConstraints=NO;
 [vc.view addSubview:button];
 [NSLayoutConstraint activateConstraints:@[[button.topAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.topAnchor constant:8],[button.centerXAnchor constraintEqualToAnchor:vc.view.centerXAnchor],[button.heightAnchor constraintEqualToConstant:44]]];
 self.window.rootViewController=vc; [self.window makeKeyAndVisible];
 return YES;
}
- (void)stage:(NSString *)s {
 self.log.text=[self.log.text stringByAppendingFormat:@"%@\n",s];
 [[NSUserDefaults standardUserDefaults] setObject:s forKey:@"jitStage"];
 [[NSUserDefaults standardUserDefaults] synchronize];
}
- (void)enableJIT {
 NSURL *file=[[NSBundle mainBundle] URLForResource:@"madeira-jit" withExtension:@"js"];
 NSData *data=file?[NSData dataWithContentsOfURL:file]:nil;
 if(!data.length){[self stage:@"JIT script missing"];return;}
 NSURLComponents *url=[NSURLComponents new];url.scheme=@"stikdebug";url.host=@"enable-jit";
 url.queryItems=@[[NSURLQueryItem queryItemWithName:@"bundle-id" value:NSBundle.mainBundle.bundleIdentifier],[NSURLQueryItem queryItemWithName:@"pid" value:[NSString stringWithFormat:@"%d",getpid()]],[NSURLQueryItem queryItemWithName:@"script-data" value:[data base64EncodedStringWithOptions:0]]];
 [self stage:@"Opening StikDebug with Madeira script"];
 [UIApplication.sharedApplication openURL:url.URL options:@{} completionHandler:^(BOOL ok){
   if(!ok){[self stage:@"StikDebug URL failed"];return;}
   __block int ticks=0;
   [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer){
     int mib[]={CTL_KERN,KERN_PROC,KERN_PROC_PID,getpid()};struct kinfo_proc info={0};size_t len=sizeof(info);
     if(UIApplication.sharedApplication.applicationState==UIApplicationStateActive && sysctl(mib,4,&info,&len,NULL,0)==0 && (info.kp_proc.p_flag&P_TRACED)){
       [timer invalidate];[self stage:@"Live debugger detected"];[self testJIT];
     }else if(++ticks>=180){[timer invalidate];[self stage:@"Timed out waiting for live debugger; execution skipped"];}
   }];
 }];
}
- (void)testJIT {
 int mib[]={CTL_KERN,KERN_PROC,KERN_PROC_PID,getpid()};
 struct kinfo_proc info={0}; size_t len=sizeof(info);
 if(sysctl(mib,4,&info,&len,NULL,0)==0 && len>0)
   [self stage:(info.kp_proc.p_flag & P_TRACED)?@"Debugger attached: YES":@"Debugger attached: NO (may have detached)"];
 else [self stage:@"Debugger status unavailable"];
 typedef int (*CSOps)(pid_t,unsigned int,void *,size_t);
 CSOps cs=(CSOps)dlsym(RTLD_DEFAULT,"csops");
 uint32_t flags=0;
 BOOL debugged=NO;
 if(cs && cs(getpid(),0,&flags,sizeof(flags))==0){
   debugged=(flags & 0x10000000u)!=0;
   [self stage:[NSString stringWithFormat:@"CS flags: 0x%08x; CS_DEBUGGED: %@",flags,debugged?@"YES":@"NO"]];
 } else [self stage:@"CS flags unavailable"];
 typedef CFTypeRef (*TaskCreate)(CFAllocatorRef);
 typedef CFTypeRef (*TaskEntitlement)(CFTypeRef,CFStringRef,CFErrorRef *);
 TaskCreate create=(TaskCreate)dlsym(RTLD_DEFAULT,"SecTaskCreateFromSelf");
 TaskEntitlement entitlement=(TaskEntitlement)dlsym(RTLD_DEFAULT,"SecTaskCopyValueForEntitlement");
 CFTypeRef task=create?create(kCFAllocatorDefault):NULL;
 if(task && entitlement){
   for(NSString *key in @[@"get-task-allow",@"com.apple.security.get-task-allow",@"com.apple.security.cs.allow-jit",@"dynamic-codesigning",@"com.apple.developer.kernel.increased-memory-limit"]){
     CFErrorRef err=NULL;
     CFTypeRef value=entitlement(task,(__bridge CFStringRef)key,&err);
     [self stage:[NSString stringWithFormat:@"%@: %@",key,value?(__bridge id)value:(err?@"unavailable":@"absent")]];
     if(value) CFRelease(value); if(err) CFRelease(err);
   }
 } else [self stage:@"Entitlement inspection unavailable"];
 if(task) CFRelease(task);
 size_t n=(size_t)getpagesize();
 int protections[]={PROT_READ|PROT_WRITE,PROT_READ|PROT_EXEC,PROT_READ|PROT_WRITE|PROT_EXEC};
 const char *names[]={"RW","RX","RWX"};
 for(int i=0;i<3;i++){
   void *p=mmap(NULL,n,protections[i],MAP_PRIVATE|MAP_ANON,-1,0);
   if(p==MAP_FAILED){ [self stage:[NSString stringWithFormat:@"mmap %s: %s",names[i],strerror(errno)]]; continue; }
   [self inspect:p label:[NSString stringWithFormat:@"mmap %s",names[i]]];
   if(i==0){
     int rc=mprotect(p,n,PROT_READ|PROT_EXEC);
     [self stage:[NSString stringWithFormat:@"mprotect RX: %@",rc==0?@"OK":[NSString stringWithUTF8String:strerror(errno)]]];
     [self inspect:p label:@"after mprotect RX"];
   }
   munmap(p,n);
 }
 void *p=mmap(NULL,n,PROT_READ|PROT_WRITE|PROT_EXEC,MAP_PRIVATE|MAP_ANON|MAP_JIT,-1,0);
 if(p==MAP_FAILED) [self stage:[NSString stringWithFormat:@"MAP_JIT: %s",strerror(errno)]];
 else { [self inspect:p label:@"MAP_JIT"]; munmap(p,n); }
 [self stage:@"Mapping diagnostics complete"];
 if(!debugged){ [self stage:@"Probe skipped: CS_DEBUGGED not confirmed"]; return; }
 n *= 16;
 [self stage:@"Madeira-inspired dual-map test (16 pages)"];
 memory_object_size_t entrySize=n;
 mach_port_t entry=MACH_PORT_NULL;
 kern_return_t kr=mach_make_memory_entry_64(mach_task_self(),&entrySize,0,MAP_MEM_NAMED_CREATE|VM_PROT_READ|VM_PROT_WRITE|VM_PROT_EXECUTE,&entry,MACH_PORT_NULL);
 [self stage:[NSString stringWithFormat:@"Named memory entry: %d",kr]];
 if(kr!=KERN_SUCCESS) return;
 vm_address_t rw=0,rx=0;
 kr=vm_map(mach_task_self(),&rw,n,0,VM_FLAGS_ANYWHERE,entry,0,FALSE,VM_PROT_READ|VM_PROT_WRITE,VM_PROT_READ|VM_PROT_WRITE,VM_INHERIT_DEFAULT);
 [self stage:[NSString stringWithFormat:@"RW alias: %d",kr]];
 if(kr==KERN_SUCCESS){
   kr=vm_map(mach_task_self(),&rx,n,0,VM_FLAGS_ANYWHERE,entry,0,FALSE,VM_PROT_READ|VM_PROT_EXECUTE,VM_PROT_READ|VM_PROT_WRITE|VM_PROT_EXECUTE,VM_INHERIT_DEFAULT);
   [self stage:[NSString stringWithFormat:@"RX alias: %d",kr]];
   if(kr==KERN_SUCCESS){
     [self inspect:(void *)rx label:@"RX before write"];
     uint32_t code[]={0x52800540,0xd65f03c0};
     memcpy((void *)rw,code,sizeof(code));
     sys_dcache_flush((void *)rw,sizeof(code));
     sys_icache_invalidate((void *)rx,sizeof(code));
     BOOL coherent=memcmp((void *)rx,code,sizeof(code))==0;
     [self stage:coherent?@"Alias coherence: PASS":@"Alias coherence: FAIL"];
     BOOL executable=[self inspect:(void *)rx label:@"RX after write"];
     [self stage:executable&&coherent?@"Dual mapping: PASS":@"Dual mapping: FAIL"];
     if(executable && coherent){
       struct sigaction sa={0},old={0}; sa.sa_flags=SA_SIGINFO; sa.sa_sigaction=trapFallback; sigemptyset(&sa.sa_mask);
       if(sigaction(SIGTRAP,&sa,&old)!=0){[self stage:@"Cannot install trap fallback"];vm_deallocate(mach_task_self(),rx,n);vm_deallocate(mach_task_self(),rw,n);mach_port_deallocate(mach_task_self(),entry);return;}
       [self stage:@"Requesting debugger page preparation"];
       void *prepared=preparePage((void *)rx,n);
       sigaction(SIGTRAP,&old,NULL);
       [self stage:[NSString stringWithFormat:@"Debugger preparation returned: %p",prepared]];
       if(prepared!=(void *)rx || ![self inspect:(void *)rx label:@"RX after preparation"]){[self stage:@"Preparation not confirmed; execution skipped"];vm_deallocate(mach_task_self(),rx,n);vm_deallocate(mach_task_self(),rw,n);mach_port_deallocate(mach_task_self(),entry);return;}
       uint32_t actual[2]={0}; memcpy(actual,(void *)rx,sizeof(actual));
       [self stage:[NSString stringWithFormat:@"RX after prepare: %08x %08x; expected %08x %08x",actual[0],actual[1],code[0],code[1]]];
       [self stage:[NSString stringWithFormat:@"RW after prepare: %08x %08x",((uint32_t *)rw)[0],((uint32_t *)rw)[1]]];
       [self stage:@"Writing final test code after preparation"];
       memcpy((void *)rw,code,sizeof(code));
       sys_dcache_flush((void *)rw,sizeof(code));
       if(memcmp((void *)rx,code,sizeof(code))!=0 || ![self inspect:(void *)rx label:@"RX after final write"]){[self stage:@"Final write verification failed; execution skipped"];vm_deallocate(mach_task_self(),rx,n);vm_deallocate(mach_task_self(),rw,n);mach_port_deallocate(mach_task_self(),entry);return;}
       sys_icache_invalidate((void *)rx,sizeof(code));
       [self stage:@"About to execute dual-map code (42)"];
       int (*probe)(void)=(int (*)(void))rx;
       int value=probe();
       [self stage:[NSString stringWithFormat:@"Execution: %@ (%d)",value==42?@"PASS":@"FAIL",value]];
       if(value==42){
         code[0]=0x52800c60;
         memcpy((void *)rw,code,sizeof(code));
         sys_dcache_flush((void *)rw,sizeof(code));
         sys_icache_invalidate((void *)rx,sizeof(code));
         if(memcmp((void *)rx,code,sizeof(code))==0 && [self inspect:(void *)rx label:@"RX after rewrite"]){
           [self stage:@"About to execute rewritten code (99)"];
           value=probe();
           [self stage:[NSString stringWithFormat:@"Rewrite execution: %@ (%d)",value==99?@"PASS":@"FAIL",value]];
         }
       }
       if(value==99){
         unsigned passed=0;
         for(unsigned i=0;i<16;i++){
           size_t offset=(size_t)i*getpagesize();
           uint32_t words[]={0x52800000u|((i+100u)<<5),0xd65f03c0};
           memcpy((void *)(rw+offset),words,sizeof(words));
           sys_dcache_flush((void *)(rw+offset),sizeof(words));
           sys_icache_invalidate((void *)(rx+offset),sizeof(words));
           if(memcmp((void *)(rx+offset),words,sizeof(words))!=0 || ![self inspect:(void *)(rx+offset) label:@"Pool page RX"]) break;
           [self stage:[NSString stringWithFormat:@"Executing pool page %u",i]];
           int (*f)(void)=(int (*)(void))(rx+offset);
           if(f()!=(int)(i+100)) break;
           passed++;
         }
         [self stage:[NSString stringWithFormat:@"Multi-page JIT: %u/16 %@",passed,passed==16?@"PASS":@"FAIL"]];
       }
     }
     vm_deallocate(mach_task_self(),rx,n);
   }
   vm_deallocate(mach_task_self(),rw,n);
 }
 mach_port_deallocate(mach_task_self(),entry);
 [self stage:@"Dual-map diagnostics complete"];
}

- (BOOL)inspect:(void *)p label:(NSString *)label {
 vm_address_t address=(vm_address_t)p; vm_size_t size=0;
 vm_region_basic_info_data_64_t info={0};
 mach_msg_type_number_t count=VM_REGION_BASIC_INFO_COUNT_64;
 mach_port_t object=MACH_PORT_NULL;
 kern_return_t kr=vm_region_64(mach_task_self(),&address,&size,VM_REGION_BASIC_INFO_64,(vm_region_info_t)&info,&count,&object);
 if(object!=MACH_PORT_NULL) mach_port_deallocate(mach_task_self(),object);
 if(kr!=KERN_SUCCESS || address>(vm_address_t)p || (vm_address_t)p-address>=size){ [self stage:[NSString stringWithFormat:@"%@: region query failed (%d)",label,kr]]; return NO; }
 [self stage:[NSString stringWithFormat:@"%@: current %c%c%c max %c%c%c",label,info.protection&VM_PROT_READ?'R':'-',info.protection&VM_PROT_WRITE?'W':'-',info.protection&VM_PROT_EXECUTE?'X':'-',info.max_protection&VM_PROT_READ?'R':'-',info.max_protection&VM_PROT_WRITE?'W':'-',info.max_protection&VM_PROT_EXECUTE?'X':'-']];
 return (info.protection & VM_PROT_EXECUTE)!=0;
}
@end
int main(int argc,char **argv){ @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(App.class)); } }
