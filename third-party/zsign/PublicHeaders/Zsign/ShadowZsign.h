#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Shadow: on-device code signing of an unpacked .app with zsign
/// (third-party/zsign). Synchronous and slow; call it off the main thread.
@interface ShadowZsign : NSObject

/// Re-signs every Mach-O and bundle inside `appPath` (a `.app` folder) with the
/// certificate from `p12Path` and embeds `provisionPath`. Entitlements come
/// from the profile. Returns nil on success, otherwise a readable error.
+ (NSString * _Nullable)signAppAtPath:(NSString *)appPath
                        provisionPath:(NSString *)provisionPath
                              p12Path:(NSString *)p12Path
                             password:(NSString *)password NS_SWIFT_NAME(sign(appPath:provisionPath:p12Path:password:));

/// The same, with a profile of its own for some nested bundles (Shadow: the
/// notification service extension). zsign gives each bundle the profile whose
/// application-identifier ends with that bundle's CFBundleIdentifier, embeds
/// it and takes the entitlements from it; a bundle no profile matches gets
/// `provisionPath`. Every profile must allow the p12's certificate.
+ (NSString * _Nullable)signAppAtPath:(NSString *)appPath
                        provisionPath:(NSString *)provisionPath
              extensionProvisionPaths:(NSArray<NSString *> *)extensionProvisionPaths
                              p12Path:(NSString *)p12Path
                             password:(NSString *)password NS_SWIFT_NAME(sign(appPath:provisionPath:extensionProvisionPaths:p12Path:password:));

/// Checks that the p12 opens with `password` and its certificate belongs to the
/// profile, without signing anything. Returns nil when the pair is usable.
+ (NSString * _Nullable)checkProvisionPath:(NSString *)provisionPath
                                   p12Path:(NSString *)p12Path
                                  password:(NSString *)password NS_SWIFT_NAME(check(provisionPath:p12Path:password:));

@end

NS_ASSUME_NONNULL_END
