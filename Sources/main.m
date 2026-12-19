#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <sys/mman.h>
#import <unistd.h>
#import <os/proc.h>
#import <errno.h>
#import <string.h>
#import <sys/sysctl.h>
#import <sys/proc.h>
#import <libkern/OSCacheControl.h>
@interface App : UIResponder <UIApplicationDelegate>
@property UIWindow *window;
@property UITextView *log;
@end
@implementation App
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
 self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
 UIViewController *vc=[UIViewController new]; vc.view.backgroundColor=UIColor.systemBackgroundColor;
 UITextView *log=[UITextView new]; log.editable=NO; log.font=[UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightRegular]; log.translatesAutoresizingMaskIntoConstraints=NO;
 [vc.view addSubview:log]; [NSLayoutConstraint activateConstraints:@[[log.topAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.topAnchor constant:60],[log.bottomAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.bottomAnchor],[log.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor constant:16],[log.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor constant:-16]]];
 id<MTLDevice> gpu=MTLCreateSystemDefaultDevice();
 log.text=[NSString stringWithFormat:@"LIBERTY MOBILE 0.4\niOS %@\nRAM: %llu MiB\nMetal: %@\n",UIDevice.currentDevice.systemVersion,NSProcessInfo.processInfo.physicalMemory/1048576,gpu.name ?: @"Unavailable"];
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
 size_t n=(size_t)getpagesize();
 [self stage:@"Trying MAP_JIT"];
 void *p=mmap(NULL,n,PROT_READ|PROT_WRITE|PROT_EXEC,MAP_PRIVATE|MAP_ANON|MAP_JIT,-1,0);
 if(p==MAP_FAILED){ [self stage:[NSString stringWithFormat:@"MAP_JIT failed: %s",strerror(errno)]]; return; }
 [self stage:@"MAP_JIT allocated; writing instructions"];
 uint32_t code[]={0x52800540,0xd65f03c0};
 memcpy(p,code,sizeof(code));
 sys_icache_invalidate(p,sizeof(code));
 [self stage:@"About to execute MAP_JIT code"];
 int result=((int (*)(void))p)();
 [self stage:[NSString stringWithFormat:@"JIT execution: %@ (%d)",result==42?@"PASS":@"FAIL",result]];
 munmap(p,n);
}
@end
int main(int argc,char **argv){ @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(App.class)); } }
