//
//  OccupancySensorViewController.m
//  BlueGecko
//
//  Created by SovanDas Maity on 16/10/23.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

#import "OccupancySensorViewController.h"
#import "CHIPUIViewUtils.h"
#import "DefaultsUtils.h"
#import "DeviceSelector.h"
#import <Matter/Matter.h>
#import "SILMatterClusterActivityLogSupport.h"
#import "UIColor+SILColors.h"
#import "BlueGecko-Swift.h"

@interface OccupancySensorViewController ()
@property (nonatomic, strong, nullable) NSNumber *cachedTemperatureMin;
@property (nonatomic, strong, nullable) NSNumber *cachedTemperatureMax;
@property (nonatomic, strong, nullable) NSNumber *cachedHumidityMin;
@property (nonatomic, strong, nullable) NSNumber *cachedHumidityMax;
@property (nonatomic, assign) NSInteger activeEndpoint;
@end

static OccupancySensorViewController * _Nullable oCurrentController = nil;

@implementation OccupancySensorViewController
@synthesize  nodeId, endPoint;
NSMutableArray * occupancyDeviceList;

- (void)viewDidLoad {
    [super viewDidLoad];
    [self.activityLogHelper resetLiveMultipleSensorTracking];
    [SILMatterClusterActivityLogSupport logControlOpenedWithHelper:self.activityLogHelper
                                                        deviceName:self.deviceName
                                                            nodeId:self.nodeId
                                                        deviceType:self.deviceType
                                           commissioningTransport:self.commissioningTransport];
    oCurrentController = self;
    occupancyDeviceList = [[NSMutableArray alloc] init];
    occupancyDeviceList = [NSMutableArray arrayWithArray:[[NSUserDefaults standardUserDefaults] objectForKey:@"saved_list"]];
    self.activeEndpoint = self.endPoint.intValue > 0 ? self.endPoint.intValue : 1;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear: animated];
    [CHIPUIViewUtils addRedLineBelowNavigationBarTo:self];
    [SILMatterClusterActivityLogSupport configureClusterScreenForViewController:self deviceName:self.deviceName deviceType:self.deviceType];
    _occupancyImg.image = [UIImage imageNamed:@"OccupencySensor_iconOff"];
    _deviceCurrentStatusLabel.hidden = YES;
    [self updateOccupancyStatusText:NO];
}

-(void)viewDidAppear:(BOOL)animated{
    [super viewDidAppear: animated];
    [self readDevice];
}

- (void)willMoveToParentViewController:(UIViewController *)parent {
    [super willMoveToParentViewController:parent];
    [SILMatterClusterActivityLogSupport handleWillMoveToParent:parent forViewController:self closedAction:^{
        [SILMatterClusterActivityLogSupport logControlClosedWithHelper:self.activityLogHelper deviceType:self.deviceType];
    }];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [SILMatterClusterActivityLogSupport handleViewDidDisappearForViewController:self closedAction:^{
        [SILMatterClusterActivityLogSupport logControlClosedWithHelper:self.activityLogHelper deviceType:self.deviceType];
    }];
    NSDictionary* userInfo = @{@"controller": @"OccupancySensorViewController"};
    [[NSNotificationCenter defaultCenter]
     postNotificationName:@"controllerNotification"
     object:self userInfo:userInfo];
}

+ (nullable OccupancySensorViewController *)currentController {
    return oCurrentController;
}

- (UInt64)loggingNodeId {
    return self.nodeId != nil ? self.nodeId.unsignedLongLongValue : 0;
}

#pragma mark - UI helpers

- (void)updateOccupancyStatusText:(BOOL)occupied {
    NSString *statusWord = occupied ? @"Occupied" : @"Unoccupied";
    NSString *full = [NSString stringWithFormat:@"Status: %@", statusWord];
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:full];
    UIFont *font = [UIFont fontWithName:@"Stolzl-Regular" size:14.0] ?: [UIFont systemFontOfSize:14];
    [attr addAttribute:NSFontAttributeName value:font range:NSMakeRange(0, full.length)];
    [attr addAttribute:NSForegroundColorAttributeName value:[UIColor sil_primaryTextColor] range:NSMakeRange(0, full.length)];
    NSRange valueRange = [full rangeOfString:statusWord];
    if (valueRange.location != NSNotFound) {
        [attr addAttribute:NSForegroundColorAttributeName value:[UIColor sil_siliconLabsRedColor] range:valueRange];
    }
    self.occupancyStatusLabel.attributedText = attr;
}

- (void)refreshTemperatureMinMaxLabel {
    NSString *minText = self.cachedTemperatureMin != nil
        ? [NSString stringWithFormat:@"%.1f °C", self.cachedTemperatureMin.shortValue / 100.0]
        : @"-- °C";
    NSString *maxText = self.cachedTemperatureMax != nil
        ? [NSString stringWithFormat:@"%.1f °C", self.cachedTemperatureMax.shortValue / 100.0]
        : @"-- °C";
    self.temperatureMinMaxLabel.text = [NSString stringWithFormat:@"Min Temp: %@  Max Temp: %@", minText, maxText];
}

- (void)refreshHumidityMinMaxLabel {
    NSString *minText = self.cachedHumidityMin != nil
        ? [NSString stringWithFormat:@"%.1f%%", self.cachedHumidityMin.shortValue / 100.0]
        : @"--%";
    NSString *maxText = self.cachedHumidityMax != nil
        ? [NSString stringWithFormat:@"%.1f%%", self.cachedHumidityMax.shortValue / 100.0]
        : @"--%";
    self.humidityMinMaxLabel.text = [NSString stringWithFormat:@"Min Hum: %@  Max Hum: %@", minText, maxText];
}

#pragma mark - Matter subscriptions

-(void)readOccupancySensor {
    NSInteger endpointVal = endPoint.intValue;
    if (endpointVal <= 0) {
        endpointVal = 1;
    }
    self.activeEndpoint = endpointVal;
    uint64_t _devId = nodeId.intValue;
    int minIntervalSeconds = 2;
    int maxIntervalSeconds = 5;

    if (MTRGetConnectedDeviceWithID(_devId, ^(MTRBaseDevice * _Nullable chipDevice, NSError * _Nullable error) {
        
        if (chipDevice) {
            [self.activityLogHelper logMultipleSensorSubscriptionStartedWithEndpoint:(int)endpointVal
                                                                              nodeId:[self loggingNodeId]
                                                                         minInterval:minIntervalSeconds
                                                                         maxInterval:maxIntervalSeconds];

            // Dedicated Occupancy attribute subscription for real-time Occupied/Unoccupied tracking.
            [self startRealtimeOccupancySubscriptionOnDevice:chipDevice endpoint:(uint16_t)endpointVal];

            [chipDevice subscribeWithQueue:dispatch_get_main_queue()
                               minInterval:minIntervalSeconds
                               maxInterval:maxIntervalSeconds
                                    params:nil
                            cacheContainer:nil
                    attributeReportHandler:^(NSArray * _Nonnull values) {
                if (!values)
                    return;
                __auto_type controller = [OccupancySensorViewController currentController];
                if (controller == nil) {
                    return;
                }
                for (MTRAttributeReport * report in values) {
                    NSNumber *cluster = report.path.cluster;
                    NSNumber *attribute = report.path.attribute;
                    NSString *errorText = report.error != nil ? report.error.localizedDescription : nil;
                    short value = [report.value isKindOfClass:[NSNumber class]] ? ((NSNumber *) report.value).shortValue : 0;

                    // Occupancy is handled by startRealtimeOccupancySubscriptionOnDevice: for reliable live updates.
                    if ([cluster isEqualToNumber:@(MTRClusterOccupancySensingID)] &&
                        [attribute isEqualToNumber:@(MTRClusterOccupancySensingAttributeOccupancyID)]) {
                        continue;
                    } else if ([cluster isEqualToNumber:@(MTRClusterTemperatureMeasurementID)] &&
                               [attribute isEqualToNumber:@(MTRClusterTemperatureMeasurementAttributeMeasuredValueID)]) {
                        if (report.error == nil && [report.value isKindOfClass:[NSNumber class]]) {
                            [controller updateTemperatureInUI:value fromSubscription:YES];
                        } else {
                            [controller.activityLogHelper logMultipleSensorTemperatureWithHundredths:0
                                                                                            endpoint:(int)controller.activeEndpoint
                                                                                              nodeId:[controller loggingNodeId]
                                                                                      isSubscription:YES
                                                                                               error:errorText];
                        }
                    } else if ([cluster isEqualToNumber:@(MTRClusterTemperatureMeasurementID)] &&
                               [attribute isEqualToNumber:@(MTRClusterTemperatureMeasurementAttributeMinMeasuredValueID)]) {
                        if (report.error == nil && [report.value isKindOfClass:[NSNumber class]]) {
                            [controller updateTemperatureMinInUI:value];
                        }
                    } else if ([cluster isEqualToNumber:@(MTRClusterTemperatureMeasurementID)] &&
                               [attribute isEqualToNumber:@(MTRClusterTemperatureMeasurementAttributeMaxMeasuredValueID)]) {
                        if (report.error == nil && [report.value isKindOfClass:[NSNumber class]]) {
                            [controller updateTemperatureMaxInUI:value];
                        }
                    } else if ([cluster isEqualToNumber:@(MTRClusterRelativeHumidityMeasurementID)] &&
                               [attribute isEqualToNumber:@(MTRClusterRelativeHumidityMeasurementAttributeMeasuredValueID)]) {
                        if (report.error == nil && [report.value isKindOfClass:[NSNumber class]]) {
                            [controller updateHumidityInUI:value fromSubscription:YES];
                        } else {
                            [controller.activityLogHelper logMultipleSensorHumidityWithHundredths:0
                                                                                         endpoint:(int)controller.activeEndpoint
                                                                                           nodeId:[controller loggingNodeId]
                                                                                   isSubscription:YES
                                                                                            error:errorText];
                        }
                    } else if ([cluster isEqualToNumber:@(MTRClusterRelativeHumidityMeasurementID)] &&
                               [attribute isEqualToNumber:@(MTRClusterRelativeHumidityMeasurementAttributeMinMeasuredValueID)]) {
                        if (report.error == nil && [report.value isKindOfClass:[NSNumber class]]) {
                            [controller updateHumidityMinInUI:value];
                        }
                    } else if ([cluster isEqualToNumber:@(MTRClusterRelativeHumidityMeasurementID)] &&
                               [attribute isEqualToNumber:@(MTRClusterRelativeHumidityMeasurementAttributeMaxMeasuredValueID)]) {
                        if (report.error == nil && [report.value isKindOfClass:[NSNumber class]]) {
                            [controller updateHumidityMaxInUI:value];
                        }
                    }
                }
                
            } eventReportHandler:^(NSArray * _Nonnull values) {
                
            } errorHandler:^(NSError * _Nonnull error) {
                NSLog(@"Status: update reportAttributeMeasuredValue completed with error %@", [error description]);
                if (self.activityLogHelper != nil) {
                    [self.activityLogHelper logClusterUserActionWithTitle:@"Multiple Sensor Subscription Error"
                                                                  details:[NSString stringWithFormat:
                                                                           @"Node ID: %llu\nEndpoint: %ld\nError: %@",
                                                                           [self loggingNodeId],
                                                                           (long)endpointVal,
                                                                           error.localizedDescription ?: @"Unknown"]];
                }
            } subscriptionEstablished:^{
                if (self.activityLogHelper != nil) {
                    [self.activityLogHelper logClusterUserActionWithTitle:@"Multiple Sensor Subscription Established"
                                                                  details:[NSString stringWithFormat:
                                                                           @"Node ID: %llu\nEndpoint: %ld\nStatus: Active",
                                                                           [self loggingNodeId],
                                                                           (long)endpointVal]];
                }
            } resubscriptionScheduled:^(NSError * _Nonnull error, NSNumber * _Nonnull resubscriptionDelay) {
                if (self.activityLogHelper != nil) {
                    [self.activityLogHelper logClusterUserActionWithTitle:@"Multiple Sensor Resubscription Scheduled"
                                                                  details:[NSString stringWithFormat:
                                                                           @"Node ID: %llu\nEndpoint: %ld\nDelay: %@s\nError: %@",
                                                                           [self loggingNodeId],
                                                                           (long)endpointVal,
                                                                           resubscriptionDelay,
                                                                           error.localizedDescription ?: @"Unknown"]];
                }
            }];

            [self readInitialSensorValuesFromDevice:chipDevice endpoint:(uint16_t)endpointVal];
            
        } else {
            NSLog(@"Status: Failed to establish a connection with the device");
            if (self.activityLogHelper != nil) {
                [self.activityLogHelper logMatterDeviceConnectionFailedWithReason:
                 error.localizedDescription ?: @"Failed to establish a connection with the device"];
            }
        }
    })) {
        NSLog(@"Status: Waiting for connection with the device");
    } else {
        NSLog(@"Status: Failed to trigger the connection with the device");
        if (self.activityLogHelper != nil) {
            [self.activityLogHelper logMatterDeviceConnectionFailedWithReason:@"Failed to trigger the connection with the device"];
        }
    }

}

- (void)startRealtimeOccupancySubscriptionOnDevice:(MTRBaseDevice *)chipDevice endpoint:(uint16_t)endpoint {
    MTRBaseClusterOccupancySensing *occupancyCluster = nil;
    if (@available(iOS 16.4, *)) {
        occupancyCluster = [[MTRBaseClusterOccupancySensing alloc] initWithDevice:chipDevice
                                                                       endpointID:@(endpoint)
                                                                            queue:dispatch_get_main_queue()];
    } else {
        occupancyCluster = [[MTRBaseClusterOccupancySensing alloc] initWithDevice:chipDevice
                                                                         endpoint:endpoint
                                                                            queue:dispatch_get_main_queue()];
    }
    if (occupancyCluster == nil) {
        return;
    }

    MTRSubscribeParams *params = [[MTRSubscribeParams alloc] initWithMinInterval:@1 maxInterval:@5];
    params.replaceExistingSubscriptions = NO;
    params.resubscribeAutomatically = YES;

    __weak typeof(self) weakSelf = self;
    [occupancyCluster subscribeAttributeOccupancyWithParams:params
                                    subscriptionEstablished:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.activityLogHelper == nil) {
            return;
        }
        [strongSelf.activityLogHelper logClusterSubscriptionStartedWithCluster:@"OccupancySensing"
                                                                     attribute:@"Occupancy"
                                                                      endpoint:endpoint];
        [strongSelf.activityLogHelper logClusterUserActionWithTitle:@"Occupancy Real-time Tracking Active"
                                                            details:[NSString stringWithFormat:
                                                                     @"Cluster: OccupancySensing (0x0406)\nAttribute: Occupancy\nMin Interval: 1s\nMax Interval: 5s\nEndpoint: %u\nNode ID: %llu\nStates: Occupied / Unoccupied",
                                                                     endpoint,
                                                                     [strongSelf loggingNodeId]]];
    } reportHandler:^(NSNumber * _Nullable value, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf == nil) {
            return;
        }
        if (error != nil || value == nil) {
            [strongSelf.activityLogHelper logMultipleSensorOccupancyWithRawValue:0
                                                                        endpoint:endpoint
                                                                          nodeId:[strongSelf loggingNodeId]
                                                                  isSubscription:YES
                                                                           error:error.localizedDescription ?: @"Missing occupancy value"];
            return;
        }
        [strongSelf updateOccupancyInUI:value.shortValue fromSubscription:YES];
    }];
}

- (void)readInitialSensorValuesFromDevice:(MTRBaseDevice *)chipDevice endpoint:(uint16_t)endpoint {
    MTRBaseClusterOccupancySensing *occupancyCluster =
        [[MTRBaseClusterOccupancySensing alloc] initWithDevice:chipDevice endpoint:endpoint queue:dispatch_get_main_queue()];
    [occupancyCluster readAttributeOccupancyWithCompletionHandler:^(NSNumber * _Nullable value, NSError * _Nullable error) {
        if (!error && value != nil) {
            [self updateOccupancyInUI:value.shortValue fromSubscription:NO];
        } else {
            [self.activityLogHelper logMultipleSensorOccupancyWithRawValue:0
                                                                  endpoint:endpoint
                                                                    nodeId:[self loggingNodeId]
                                                            isSubscription:NO
                                                                     error:error.localizedDescription];
        }
    }];

    MTRBaseClusterTemperatureMeasurement *temperatureCluster =
        [[MTRBaseClusterTemperatureMeasurement alloc] initWithDevice:chipDevice endpoint:endpoint queue:dispatch_get_main_queue()];
    [temperatureCluster readAttributeMeasuredValueWithCompletionHandler:^(NSNumber * _Nullable value, NSError * _Nullable error) {
        if (!error && value != nil) {
            [self updateTemperatureInUI:value.shortValue fromSubscription:NO];
        } else {
            [self.activityLogHelper logMultipleSensorTemperatureWithHundredths:0
                                                                      endpoint:endpoint
                                                                        nodeId:[self loggingNodeId]
                                                                isSubscription:NO
                                                                         error:error.localizedDescription];
        }
    }];
    [temperatureCluster readAttributeMinMeasuredValueWithCompletionHandler:^(NSNumber * _Nullable value, NSError * _Nullable error) {
        if (!error && value != nil) {
            [self updateTemperatureMinInUI:value.shortValue];
        }
    }];
    [temperatureCluster readAttributeMaxMeasuredValueWithCompletionHandler:^(NSNumber * _Nullable value, NSError * _Nullable error) {
        if (!error && value != nil) {
            [self updateTemperatureMaxInUI:value.shortValue];
        }
    }];

    MTRBaseClusterRelativeHumidityMeasurement *humidityCluster =
        [[MTRBaseClusterRelativeHumidityMeasurement alloc] initWithDevice:chipDevice endpoint:endpoint queue:dispatch_get_main_queue()];
    [humidityCluster readAttributeMeasuredValueWithCompletionHandler:^(NSNumber * _Nullable value, NSError * _Nullable error) {
        if (!error && value != nil) {
            [self updateHumidityInUI:value.shortValue fromSubscription:NO];
        } else {
            [self.activityLogHelper logMultipleSensorHumidityWithHundredths:0
                                                                   endpoint:endpoint
                                                                     nodeId:[self loggingNodeId]
                                                             isSubscription:NO
                                                                      error:error.localizedDescription];
        }
    }];
    [humidityCluster readAttributeMinMeasuredValueWithCompletionHandler:^(NSNumber * _Nullable value, NSError * _Nullable error) {
        if (!error && value != nil) {
            [self updateHumidityMinInUI:value.shortValue];
        }
    }];
    [humidityCluster readAttributeMaxMeasuredValueWithCompletionHandler:^(NSNumber * _Nullable value, NSError * _Nullable error) {
        if (!error && value != nil) {
            [self updateHumidityMaxInUI:value.shortValue];
        }
    }];
}

- (void)updateOccupancyInUI:(int)occupancyBitmap fromSubscription:(BOOL)isSubscription {
    BOOL occupied = (occupancyBitmap & 0x1) != 0;
    _occupancyImg.image = [UIImage imageNamed:occupied ? @"OccupencySensor_iconOn" : @"OccupencySensor_iconOff"];
    [self updateOccupancyStatusText:occupied];
    if (self.activityLogHelper == nil) {
        return;
    }
    // Prefer dedicated live Occupied/Unoccupied activity tracking.
    [self.activityLogHelper logLiveOccupancyStatusWithRawValue:occupancyBitmap
                                                      endpoint:(int)self.activeEndpoint
                                                        nodeId:[self loggingNodeId]
                                                        source:isSubscription ? @"Subscription" : @"Read"];
}

- (void)updateTempInUI:(int)newTemp {
    [self updateOccupancyInUI:newTemp fromSubscription:YES];
}

- (void)updateTemperatureInUI:(int)measuredHundredths fromSubscription:(BOOL)isSubscription {
    self.temperatureValueLabel.text = [NSString stringWithFormat:@"%.2f °C", measuredHundredths / 100.0];
    [self.activityLogHelper logMultipleSensorTemperatureWithHundredths:measuredHundredths
                                                              endpoint:(int)self.activeEndpoint
                                                                nodeId:[self loggingNodeId]
                                                        isSubscription:isSubscription
                                                                 error:nil];
}

- (void)updateTemperatureMinInUI:(int)measuredHundredths {
    self.cachedTemperatureMin = @(measuredHundredths);
    [self refreshTemperatureMinMaxLabel];
    [self.activityLogHelper logMultipleSensorTemperatureLimitsWithMinHundredths:@(measuredHundredths)
                                                                  maxHundredths:self.cachedTemperatureMax
                                                                       endpoint:(int)self.activeEndpoint
                                                                         nodeId:[self loggingNodeId]];
}

- (void)updateTemperatureMaxInUI:(int)measuredHundredths {
    self.cachedTemperatureMax = @(measuredHundredths);
    [self refreshTemperatureMinMaxLabel];
    [self.activityLogHelper logMultipleSensorTemperatureLimitsWithMinHundredths:self.cachedTemperatureMin
                                                                  maxHundredths:@(measuredHundredths)
                                                                       endpoint:(int)self.activeEndpoint
                                                                         nodeId:[self loggingNodeId]];
}

- (void)updateHumidityInUI:(int)measuredHundredths fromSubscription:(BOOL)isSubscription {
    self.humidityValueLabel.text = [NSString stringWithFormat:@"%.1f%%", measuredHundredths / 100.0];
    [self.activityLogHelper logMultipleSensorHumidityWithHundredths:measuredHundredths
                                                           endpoint:(int)self.activeEndpoint
                                                             nodeId:[self loggingNodeId]
                                                     isSubscription:isSubscription
                                                              error:nil];
}

- (void)updateHumidityMinInUI:(int)measuredHundredths {
    self.cachedHumidityMin = @(measuredHundredths);
    [self refreshHumidityMinMaxLabel];
    [self.activityLogHelper logMultipleSensorHumidityLimitsWithMinHundredths:@(measuredHundredths)
                                                               maxHundredths:self.cachedHumidityMax
                                                                    endpoint:(int)self.activeEndpoint
                                                                      nodeId:[self loggingNodeId]];
}

- (void)updateHumidityMaxInUI:(int)measuredHundredths {
    self.cachedHumidityMax = @(measuredHundredths);
    [self refreshHumidityMinMaxLabel];
    [self.activityLogHelper logMultipleSensorHumidityLimitsWithMinHundredths:self.cachedHumidityMin
                                                               maxHundredths:@(measuredHundredths)
                                                                    endpoint:(int)self.activeEndpoint
                                                                      nodeId:[self loggingNodeId]];
}

-(void) readDevice {
    NSInteger endpoint = self.endPoint.intValue > 0 ? self.endPoint.intValue : 1;
    self.activeEndpoint = endpoint;
    uint64_t _devId = nodeId.intValue;
    [self.activityLogHelper logMultipleSensorConnectingWithNodeId:[self loggingNodeId] endpoint:(int)endpoint];
    [SVProgressHUD showWithStatus: @"Connecting to commissioned device..."];
    if (MTRGetConnectedDeviceWithID(_devId, ^(MTRBaseDevice * _Nullable chipDevice, NSError * _Nullable error) {
        if (chipDevice) {
            MTRBaseClusterDescriptor * descriptorCluster =
            [[MTRBaseClusterDescriptor alloc] initWithDevice:chipDevice
                                                    endpoint:1
                                                       queue:dispatch_get_main_queue()];
            
            [descriptorCluster readAttributeDeviceListWithCompletionHandler:^(NSArray * _Nullable value, NSError * _Nullable error) {
                 [SILMatterClusterActivityLogSupport logDescriptorResultWithHelper:self.activityLogHelper error:error];
                if (error) {
                    [self setDeviceStatus:@"0" nodeId:self->nodeId];
                    return;
                }
                [self setDeviceStatus:@"1" nodeId:self->nodeId];
            }];

        } else {
            if (self.activityLogHelper != nil) {
                [self.activityLogHelper logMatterDeviceConnectionFailedWithReason:
                 error.localizedDescription ?: @"Device unavailable"];
            }
            [self setDeviceStatus:@"0" nodeId:self->nodeId];
        }
    })) {
    } else {
        if (self.activityLogHelper != nil) {
            [self.activityLogHelper logMatterDeviceConnectionFailedWithReason:@"Failed to trigger the connection with the device"];
        }
        [self setDeviceStatus:@"0" nodeId:self->nodeId];
    }
}

- (void)setDeviceStatus:(NSString *)connected nodeId:(NSNumber *)node_id{
    NSUInteger index2 = [occupancyDeviceList indexOfObjectPassingTest:^BOOL(NSDictionary *item, NSUInteger idx, BOOL *stop) {
        BOOL found = [[item objectForKey:@"nodeId"] intValue] == node_id.intValue;
        return found;
    }];

    if([occupancyDeviceList count] > 0){
        NSNumber *nodeId = [occupancyDeviceList[index2] valueForKey:@"nodeId"];
        NSString *deviceType = [occupancyDeviceList[index2] valueForKey:@"deviceType"];
        
        NSMutableDictionary * deviceDic = [[NSMutableDictionary alloc] init];
        [deviceDic setObject:deviceType forKey:@"deviceType"];
        [deviceDic setObject:nodeId forKey:@"nodeId"];
        [deviceDic setObject:@1 forKey:@"endPoint"];
        [deviceDic setObject:connected forKey:@"isConnected"];
        [deviceDic setObject:[occupancyDeviceList[index2] valueForKey:@"title"] forKey:@"title"];

        [deviceDic setObject:[NSString stringWithFormat:@"%@", @"false"] forKey:@"isBinded"];
        [deviceDic setObject:[NSString stringWithFormat:@"%@", @""] forKey:@"connectedToDeviceType"];
        [deviceDic setObject:[NSString stringWithFormat:@"%@", @""] forKey:@"connectedToDeviceName"];
        [deviceDic setObject:[NSString stringWithFormat:@"%@", @""] forKey:@"connectedToNodeId"];

        [occupancyDeviceList replaceObjectAtIndex:index2 withObject:deviceDic];
    }
    [[NSUserDefaults standardUserDefaults] setObject:occupancyDeviceList forKey:@"saved_list"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    NSLog(@"deviceListTemp:- %@",occupancyDeviceList);
    [SVProgressHUD dismiss];
    if([connected isEqualToString:@"0"]){
        [SILMatterClusterActivityLogSupport logDisconnectedWithHelper:self.activityLogHelper nodeId:node_id reason:@"Device is offline"];
        [self showAlertPopup:@"Device is offline, Please check the device connectivity."];
    }else{
        [self readOccupancySensor];
    }
}

-(void) showAlertPopup:(NSString *) message {
    [SILMatterClusterActivityLogSupport logDisconnectedWithHelper:self.activityLogHelper nodeId:self.nodeId reason:message];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Alert" message: message preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction *ok = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:^(UIAlertAction * action) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.navigationController popViewControllerAnimated: YES];
        });
    }];
    [alert addAction:ok];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
