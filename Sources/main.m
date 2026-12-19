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
#import <Security/Security.h>
#import <libkern/OSCacheControl.h>
static BOOL runX86(const uint8_t *code,size_t size,uint32_t *result){
 uint32_t eax=0; size_t pc=0;
 for(unsigned steps=0;steps<100 && pc<size;steps++){
   uint8_t op=code[pc++];
   if(op==0xc3){ *result=eax; return YES; }
   if(op==0xb8 || op==0x05 || op==0x2d){
     if(size-pc<4) return NO;
     uint32_t imm=(uint32_t)code[pc]|((uint32_t)code[pc+1]<<8)|((uint32_t)code[pc+2]<<16)|((uint32_t)code[pc+3]<<24); pc+=4;
     if(op==0xb8) eax=imm; else if(op==0x05) eax+=imm; else eax-=imm;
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
 log.text=[NSString stringWithFormat:@"LIBERTY MOBILE 0.10\niOS %@\nRAM: %llu MiB\nMetal: %@\n",UIDevice.currentDevice.systemVersion,NSProcessInfo.processInfo.physicalMemory/1048576,gpu.name ?: @"Unavailable"];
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
 [report appendString:@"JIT: waiting for manual test\n"];
 log.text=report;
 UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
 [button setTitle:@"Test JIT" forState:UIControlStateNormal];
 [button addTarget:self action:@selector(testJIT) forControlEvents:UIControlEventTouchUpInside];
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
 for(int mode=0;mode<3;mode++){
   void *q=mmap(NULL,n,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);
   if(q==MAP_FAILED){ [self stage:@"Probe allocation failed"]; continue; }
   [self stage:[NSString stringWithFormat:@"Probe %d (%@)",mode,(@[@"untouched",@"data write",@"instruction write"])[mode]]];
   [self inspect:q label:@"Before write"];
   if(mode==1) *((volatile uint32_t *)q)=0x12345678;
   if(mode==2){ uint32_t code[]={0x52800540,0xd65f03c0}; memcpy(q,code,sizeof(code)); }
   [self inspect:q label:@"After write"];
   int rc=mprotect(q,n,PROT_READ|PROT_EXEC);
   [self stage:[NSString stringWithFormat:@"mprotect: %@",rc==0?@"OK":[NSString stringWithUTF8String:strerror(errno)]]];
   [self inspect:q label:@"After RX"];
   sys_icache_invalidate(q,8);
   [self inspect:q label:@"After cache sync"];
   munmap(q,n);
 }
 [self stage:@"Diagnostics complete; no generated code executed"];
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
