#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN
@interface NRCarPlayDecoder : NSObject
- (nullable instancetype)initWithHEVC:(BOOL)hevc;
- (nullable CGImageRef)decodeChunk:(NSData *)chunk CF_RETURNS_RETAINED;
@end
NS_ASSUME_NONNULL_END
