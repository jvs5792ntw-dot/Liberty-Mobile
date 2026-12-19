#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <sys/mman.h>
#import <unistd.h>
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
 log.text=[NSString stringWithFormat:@"LIBERTY MOBILE 0.1\niOS %@\nRAM: %llu MiB\nMetal: %@\n",UIDevice.currentDevice.systemVersion,NSProcessInfo.processInfo.physicalMemory/1048576,gpu.name ?: @"Unavailable"];
 self.window.rootViewController=vc; [self.window makeKeyAndVisible];
 return YES;
}
@end
int main(int argc,char **argv){ @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(App.class)); } }
