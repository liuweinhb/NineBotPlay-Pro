#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
NS_ASSUME_NONNULL_BEGIN
@interface NRMPEGEncoder : NSObject
- (nullable instancetype)initWithFPS:(int)fps bitRate:(int)bitRate;
- (nullable NSData *)encodeImage:(CGImageRef)image keyframe:(BOOL *)keyframe error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
