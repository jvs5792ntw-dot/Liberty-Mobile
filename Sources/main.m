#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <sys/mman.h>
#import <unistd.h>
#import <os/proc.h>
#import <errno.h>
#import <string.h>
#import <libkern/OSCacheControl.h>
@interface App : UIResponder <UIApplicationDelegate>
@property UIWindow *window;
@end
@implementation App
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
 self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
 UIViewController *vc=[UIViewController new]; vc.view.backgroundColor=UIColor.systemBackgroundColor;
 UITextView *log=[UITextView new]; log.editable=NO; log.font=[UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightRegular]; log.translatesAutoresizingMaskIntoConstraints=NO;
 [vc.view addSubview:log]; [NSLayoutConstraint activateConstraints:@[[log.topAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.topAnchor],[log.bottomAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.bottomAnchor],[log.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor constant:16],[log.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor constant:-16]]];
 id<MTLDevice> gpu=MTLCreateSystemDefaultDevice();
 log.text=[NSString stringWithFormat:@"LIBERTY MOBILE 0.3\niOS %@\nRAM: %llu MiB\nMetal: %@\n",UIDevice.currentDevice.systemVersion,NSProcessInfo.processInfo.physicalMemory/1048576,gpu.name ?: @"Unavailable"];
 NSMutableString *report=[log.text mutableCopy];
 [report appendFormat:@"Available process memory: %zu MiB\n",os_proc_available_memory()/1048576];
 size_t n=(size_t)getpagesize();
 void *p=mmap(NULL,n,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);
 if(p==MAP_FAILED) [report appendFormat:@"JIT mmap failed: %s\n",strerror(errno)];
 else {
   uint32_t code[]={0x52800540,0xd65f03c0};
   memcpy(p,code,sizeof(code));
   sys_icache_invalidate(p,sizeof(code));
   if(mprotect(p,n,PROT_READ|PROT_EXEC)!=0) [report appendFormat:@"JIT RX failed: %s\n",strerror(errno)];
   else {
     [report appendString:@"JIT RX mapping: OK\n"];
     int (*generated)(void)=(int (*)(void))p;
     int result=generated();
     [report appendFormat:@"JIT execution: %@ (returned %d, expected 42)\n",result==42?@"PASS":@"FAIL",result];
     if(mprotect(p,n,PROT_READ|PROT_WRITE)==0){
       uint32_t second[]={0x52800c60,0xd65f03c0};
       memcpy(p,second,sizeof(second));
       sys_icache_invalidate(p,sizeof(second));
       if(mprotect(p,n,PROT_READ|PROT_EXEC)==0){
         int updated=generated();
         [report appendFormat:@"JIT rewrite: %@ (returned %d, expected 99)\n",updated==99?@"PASS":@"FAIL",updated];
       } else [report appendFormat:@"JIT second RX failed: %s\n",strerror(errno)];
     } else [report appendFormat:@"JIT rewrite RW failed: %s\n",strerror(errno)];
   }
   munmap(p,n);
 }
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
 log.text=report;
 self.window.rootViewController=vc; [self.window makeKeyAndVisible];
 return YES;
}
@end
int main(int argc,char **argv){ @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(App.class)); } }
