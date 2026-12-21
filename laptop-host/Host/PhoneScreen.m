#import "PhoneScreen.h"
#import <CoreGraphics/CoreGraphics.h>

// macOS provides these virtual display classes at runtime. Keep their use
// isolated so physical display sessions also work on hosts without them.
@protocol ScreenDescriptor
@property uint32_t vendorID, productID, serialNum, maxPixelsWide, maxPixelsHigh;
@property(copy) NSString *name;
@property CGSize sizeInMillimeters;
@property(strong) dispatch_queue_t queue;
@property CGPoint redPrimary, greenPrimary, bluePrimary, whitePoint;
@end
@protocol ScreenTiming
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)rate;
@end
@protocol ScreenConfiguration
@property uint32_t hiDPI;
@property(copy) NSArray *modes;
@end
@protocol ScreenDevice
- (instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
@property(readonly) uint32_t displayID;
@end

@implementation PhoneScreen {
    id<ScreenDevice> _device;
}
+ (BOOL)available {
    return NSClassFromString(@"CGVirtualDisplayDescriptor") &&
        NSClassFromString(@"CGVirtualDisplaySettings") &&
        [NSClassFromString(@"CGVirtualDisplayMode") instancesRespondToSelector:@selector(initWithWidth:height:refreshRate:)] &&
        [NSClassFromString(@"CGVirtualDisplay") instancesRespondToSelector:@selector(applySettings:)];
}
- (uint32_t)screenID { return _device.displayID; }
- (BOOL)resizeWidth:(uint32_t)w height:(uint32_t)h {
    if (![PhoneScreen available] || w < 480 || h < 480 || w > 2560 || h > 2560) return NO;
    @try {
        id<ScreenDevice> device = _device;
        if (!device) {
            id<ScreenDescriptor> spec = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
            spec.name = @"Laptop Mode";
            spec.queue = dispatch_get_main_queue();
            spec.vendorID = 0x4C4D;
            spec.productID = 1;
            spec.serialNum = arc4random_uniform(0x7ffffffe) + 1;
            spec.maxPixelsWide = 3840;
            spec.maxPixelsHigh = 3840;
            spec.sizeInMillimeters = CGSizeMake(w * 0.24, h * 0.24);
            spec.whitePoint = CGPointMake(0.3127, 0.329);
            spec.redPrimary = CGPointMake(0.64, 0.33);
            spec.greenPrimary = CGPointMake(0.30, 0.60);
            spec.bluePrimary = CGPointMake(0.15, 0.06);
            device = [(id<ScreenDevice>)[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:spec];
        }
        id<ScreenTiming> timing = [(id<ScreenTiming>)[NSClassFromString(@"CGVirtualDisplayMode") alloc]
            initWithWidth:w height:h refreshRate:60];
        id<ScreenConfiguration> config = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        config.hiDPI = 0;
        config.modes = @[timing];
        if (![device applySettings:config] || !device.displayID) return NO;
        _device = device;
        return YES;
    } @catch (NSException *exception) {
        return NO;
    }
}
@end
