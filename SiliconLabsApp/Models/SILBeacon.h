//
//  SILBeacon.h
//  SiliconLabsApp
//
//  Created by Colden Prime on 1/21/15.
//  Copyright (c) 2015 SiliconLabs. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>
@class EddystoneBeacon ,TLMData;

typedef NS_ENUM(NSInteger, SILBeaconType) {
    SILBeaconTypeUnspecified,
    SILBeaconTypeIBeacon,
    SILBeaconTypeAltBeacon,
    SILBeaconTypeEddystone,
    SILBeaconTypeFindMyApple,
    SILBeaconTypeFindMyGoogle
};

typedef NS_ENUM(NSInteger, SILEddystoneBeaconType) {
    SILEddystoneBeaconTypeUnspecified,
    SILEddystoneBeaconTypeUID,
    SILEddystoneBeaconTypeURL,
    SILEddystoneBeaconTypeTLMUnencrypted,
    SILEddystoneBeaconTypeTLMEncrypted,
    SILEddystoneBeaconTypeEID
};

extern NSString * const SILBeaconUnspecified;
extern NSString * const SILBeaconIBeacon;
extern NSString * const SILBeaconAltBeacon;
extern NSString * const SILBeaconEddystone;
extern NSString * const SILBeaconFindMyApple;
extern NSString * const SILBeaconFindMyG;

@interface SILBeacon : NSObject

@property (strong, nonatomic) NSString *name;
@property (strong, nonatomic) NSString *UUIDString;
@property (assign, nonatomic) u_int16_t major;
@property (assign, nonatomic) u_int16_t minor;
@property (assign, nonatomic) int8_t calibrationPower;
@property (strong, nonatomic) NSNumber *txPower;
@property (strong, nonatomic) CLBeacon *beacon; //used by iBeacons
@property (strong, nonatomic) NSString *manufacturerID; // used by AltBeacons / Find My Apple
@property (strong, nonatomic) NSNumber *refRSSI; //used by AltBeacons
@property (strong, nonatomic) NSString *beaconNamespace; //used by Eddystone
@property (strong, nonatomic) NSString *instance; //used by Eddystone
@property (strong, nonatomic) NSURL *url; //used by Eddystone
@property (strong, nonatomic) TLMData *tlmData; //used by Eddystone
@property (nonatomic) SILBeaconType type;
@property (nonatomic) SILEddystoneBeaconType eddystoneBeaconType; // used by Eddystone
@property (nonatomic) NSData* eddystoneData; // used by Eddystone / Find My G service data

/// Find My Apple subtype (e.g. AirTag / Find My Accessory) or Google tracking mode label.
@property (copy, nonatomic, nullable) NSString *findMySubtype;
@property (strong, nonatomic, nullable) NSNumber *findMyStatusByte;
@property (strong, nonatomic, nullable) NSNumber *findMyFrameType;
@property (strong, nonatomic, nullable) NSNumber *findMyEIDLength;
@property (copy, nonatomic, nullable) NSString *findMyRawPayloadHex;

/// Google Find Hub (FMDN).
@property (copy, nonatomic, nullable) NSString *findHubServiceUUID;
@property (copy, nonatomic, nullable) NSString *findHubCurve;
@property (copy, nonatomic, nullable) NSString *findHubBatteryState;
@property (copy, nonatomic, nullable) NSString *findHubHashedFlags;
@property (copy, nonatomic, nullable) NSString *findHubEphemeralIdentifier;
@property (strong, nonatomic, nullable) NSNumber *findHubUnwantedTrackingProtection;

+ (instancetype)beaconWithAdvertisment:(NSDictionary *)advertisement name:(NSString *)name error:(NSError **)error;
+ (instancetype)beaconWithIBeacon:(CLBeacon *)beacon;
+ (instancetype)beaconWithEddystone:(NSData*)eddystoneServiceData;

@end
