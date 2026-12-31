#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL MDChargeLimitIsSupported(NSError **error);
FOUNDATION_EXPORT NSArray<NSNumber *> * _Nullable MDChargeLimitAvailableLimits(NSError **error);
FOUNDATION_EXPORT NSInteger MDChargeLimitCurrentLimit(NSError **error);
FOUNDATION_EXPORT BOOL MDChargeLimitSetLimit(NSInteger limit, NSError **error);

typedef NS_ENUM(NSInteger, MDExternalSmartProtocol) {
    MDExternalSmartProtocolNone = 0,
    MDExternalSmartProtocolNVMe = 1,
    MDExternalSmartProtocolATA = 2,
};

typedef struct {
    MDExternalSmartProtocol protocol;
    BOOL ataThresholdExceeded;
    uint32_t rawDataLength;
    uint8_t rawData[512];
} MDExternalSmartRawReading;

FOUNDATION_EXPORT BOOL MDReadExternalSmartForBSDName(NSString *bsdName, MDExternalSmartRawReading *outReading);
FOUNDATION_EXPORT BOOL MDReadInternalSmartForBSDName(NSString *bsdName, MDExternalSmartRawReading *outReading);

NS_ASSUME_NONNULL_END
