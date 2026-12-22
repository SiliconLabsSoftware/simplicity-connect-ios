//
//  SILLogDataModel.h
//  SiliconLabsApp
//
//  Created by Kamil Czajka on 21/02/2020.
//  Copyright © 2020 SiliconLabs. All rights reserved.
//

#ifndef SILLogDataModel_h
#define SILLogDataModel_h

@interface SILLogDataModel : NSObject 

@property (nonatomic, strong, readwrite) NSString* timestamp;
@property (nonatomic, strong, readwrite) NSString* logTitle;
@property (nonatomic, strong, readwrite) NSString* logSubtitle;
@property (nonatomic, strong, readwrite) NSString* logDescription;
@property (nonatomic, strong, readwrite) NSString* partitionKey;

- (instancetype)initWithDesctiption:(NSString*)description;
+ (NSString*)prepareLogDescription:(NSString*)title andPeripheral:(CBPeripheral*)peripheral andError:(NSError*)error;
+ (NSString*)prepareLogDescription:(NSString *)title andCharacteristic:(CBCharacteristic*)characteristic andPeripheral:(CBPeripheral *)peripheral andError:(NSError *)error;
+ (NSString*)prepareLogDescriptionForWriteValueOfCharacteristic:(CBCharacteristic*)characteristic andPeripheral:(CBPeripheral *)peripheral andError:(NSError *)error andData:(NSData*)data;
+ (NSString*)prepareLogDescriptionForUpdateValueOfCharacteristic:(CBCharacteristic*)characteristic andPeripheral:(CBPeripheral *)peripheral andError:(NSError *)error;
+ (NSString*)prepareLogDescription:(NSString *)title andDescriptor:(CBDescriptor*)descriptor andPeripheral:(CBPeripheral *)peripheral andError:(NSError *)error;

@end

#endif /* SILLogDataModel_h */
