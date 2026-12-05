#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN
@interface NRCarPlayDecoder : NSObject
- (nullable instancetype)initWithHEVC:(BOOL)hevc;
- (nullable instancetype)initWithHEVC:(BOOL)hevc maximumWidth:(int)width maximumHeight:(int)height
    NS_SWIFT_NAME(init(hevc:maximumWidth:maximumHeight:));
- (nullable CGImageRef)decodeAccessUnit:(NSData *)unit CF_RETURNS_RETAINED;
- (nullable CGImageRef)decodeChunk:(NSData *)chunk CF_RETURNS_RETAINED;
@end
NS_ASSUME_NONNULL_END
