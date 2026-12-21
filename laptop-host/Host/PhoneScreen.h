#import <Foundation/Foundation.h>

@interface PhoneScreen : NSObject
@property(nonatomic, readonly) uint32_t screenID;
+ (BOOL)available;
- (BOOL)resizeWidth:(uint32_t)width height:(uint32_t)height;
@end
