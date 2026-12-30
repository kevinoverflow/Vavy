#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Confined to the speech actor. Returns 48 kHz mono signed 16-bit PCM.
@interface VieNeuEngine : NSObject
- (nullable instancetype)initWithDirectory:(NSString *)directory error:(NSError **)error;
- (nullable NSData *)render:(NSArray<NSNumber *> *)tokens
                     preset:(NSString *)preset
                  maxFrames:(NSInteger)maxFrames
                  cancelled:(BOOL (^)(void))cancelled
                      error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
