#import <UIKit/UIKit.h>

/// One Bloody window per controller. Link the app's generated BloodyApp.h and
/// archive, this adapter, and mac/metal_mac.m. Main thread only.
@interface BloodyViewController : UIViewController
- (instancetype)initWithSnapshotURL:(NSURL *)url;
@end
