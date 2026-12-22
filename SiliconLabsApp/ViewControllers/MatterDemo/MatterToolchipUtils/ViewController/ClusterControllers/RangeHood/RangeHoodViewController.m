//
//  RangeHoodViewController.m
//  BlueGecko
//
//  Created by Mantosh Kumar on 20/01/26.
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

#import "RangeHoodViewController.h"
#import "RangeHoodDeviceManager.h"
#import "UIColor+SILColors.h"
#import "UIButton+SILMatterStyle.h"
#import "CHIPUIViewUtils.h"
#import "SILMatterClusterActivityLogSupport.h"
#import "BlueGecko-Swift.h"

@interface RangeHoodViewController ()

@property (strong, nonatomic) NSMutableArray *rangeHoodDeviceList;
@property (assign, nonatomic) BOOL didLogFanModeSubscriptionStarted;
@property (strong, nonatomic, nullable) NSNumber *lastReportedFanMode;

@end

@implementation RangeHoodViewController

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    [SILMatterClusterActivityLogSupport logControlOpenedWithHelper:self.activityLogHelper
                                                        deviceName:self.deviceName
                                                            nodeId:self.nodeId
                                                        deviceType:self.deviceType
                                           commissioningTransport:self.commissioningTransport];
    
    self.rangeHoodDeviceList = [NSMutableArray arrayWithArray:[[NSUserDefaults standardUserDefaults] objectForKey:@"saved_list"]];
    
    self.deviceManager = [[RangeHoodDeviceManager alloc] initWithNodeId:self.nodeId];
    
    [self setupUI];
    [self checkDeviceConnection];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [CHIPUIViewUtils addRedLineBelowNavigationBarTo:self];
    [SILMatterClusterActivityLogSupport configureClusterScreenForViewController:self deviceName:self.deviceName deviceType:self.deviceType];
    [self readFanState];
    [self readFanMode];
    [self readLightState];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self subscribeToFanModeChanges];
}

- (void)updateFanUIFromFanMode:(NSNumber *)fanMode {
    [self updateFanButtonStates:[RangeHoodDeviceManager isFanOnForFanMode:fanMode]];
}

- (void)logFanStateReceivedIfNeededForFanMode:(NSNumber *)fanMode {
    if (self.activityLogHelper == nil || fanMode == nil) {
        return;
    }
    if (self.lastReportedFanMode != nil && [self.lastReportedFanMode isEqualToNumber:fanMode]) {
        return;
    }
    self.lastReportedFanMode = fanMode;
    NSString *state = [RangeHoodDeviceManager fanStateDescriptionForFanMode:fanMode];
    [self.activityLogHelper logRangeHoodFanStateReceivedWithState:state
                                                         endpoint:(int)[self fanEndpoint]];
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
    NSDictionary *userInfo = @{@"controller": @"RangeHoodViewController"};
    [[NSNotificationCenter defaultCenter] postNotificationName:@"controllerNotification"
                                                        object:self
                                                      userInfo:userInfo];
}

#pragma mark - UI Setup

- (void)setupUI {
    [self.fanOnButton applySILMatterOutlinedStyleWithTitle:@"ON"];
    [self.fanOffButton applySILMatterOutlinedStyleWithTitle:@"OFF"];
    [self.lightOnButton applySILMatterOutlinedStyleWithTitle:@"ON"];
    [self.lightOffButton applySILMatterOutlinedStyleWithTitle:@"OFF"];
    
    // Set initial states
    [self updateFanButtonStates:NO];
    [self updateLightButtonStates:NO];
}

- (void)updateFanButtonStates:(BOOL)isOn {
    [self.fanOnButton setSILMatterActive:isOn];
    [self.fanOffButton setSILMatterActive:!isOn];

    self.fanImageView.image = [[UIImage imageNamed:@"icon_fan"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (isOn) {
        self.fanStatusLabel.text = @"ON";
        self.fanStatusLabel.textColor = [UIColor sil_greenColor];
        self.fanImageView.tintColor = [UIColor systemRedColor];
    } else {
        self.fanStatusLabel.text = @"OFF";
        self.fanStatusLabel.textColor = [UIColor appPrimaryBrand];
        self.fanImageView.tintColor = [UIColor systemGrayColor];
    }
}

- (void)updateLightButtonStates:(BOOL)isOn {
    [self.lightOnButton setSILMatterActive:isOn];
    [self.lightOffButton setSILMatterActive:!isOn];

    if (isOn) {
        self.lightStatusLabel.text = @"ON";
        self.lightStatusLabel.textColor = [UIColor sil_greenColor];
        self.lightImageView.image = [UIImage imageNamed:@"light_icon"];
        self.lightImageView.tintColor = [UIColor systemYellowColor];
    } else {
        self.lightStatusLabel.text = @"OFF";
        self.lightStatusLabel.textColor = [UIColor appPrimaryBrand];
        self.lightImageView.image = [UIImage imageNamed:@"light_icon"];
        self.lightImageView.tintColor = [UIColor systemGrayColor];
    }
}

#pragma mark - Device Operations

- (NSInteger)fanEndpoint {
    return self.deviceManager.fanEndpoint != nil ? self.deviceManager.fanEndpoint.integerValue : 1;
}

- (NSInteger)lightEndpoint {
    return self.deviceManager.lightEndpoint != nil ? self.deviceManager.lightEndpoint.integerValue : 2;
}

- (void)checkDeviceConnection {
    [SVProgressHUD showWithStatus:@"Connecting to device..."];
    [self.deviceManager checkConnectionWithCompletion:^(BOOL connected) {
        [self saveDeviceStatus:connected ? @"1" : @"0"];
    }];
}

- (void)readFanState {
    [self.deviceManager readFanStateWithCompletion:^(BOOL isOn, NSError * _Nullable error) {
        if (self.activityLogHelper != nil) {
            [self.activityLogHelper logClusterAttributeReadWithCluster:@"OnOff"
                                                             attribute:@"Fan"
                                                                 value:isOn ? @"ON" : @"OFF"
                                                              endpoint:(int)[self fanEndpoint]
                                                                 error:(error != nil ? error.localizedDescription : nil)];
        }
        if (error) {
            NSLog(@"Error reading fan state: %@", error);
            return;
        }
        NSLog(@"Fan state: %@ (1=ON, 0=OFF)", @(isOn));
        [self updateFanButtonStates:isOn];
    }];
}

- (void)readFanMode {
    [self.deviceManager readFanModeWithCompletion:^(NSNumber * _Nullable fanMode, NSError * _Nullable error) {
        if (self.activityLogHelper != nil) {
            NSString *value = fanMode != nil ? [RangeHoodDeviceManager fanStateDescriptionForFanMode:fanMode] : @"Unknown";
            [self.activityLogHelper logClusterAttributeReadWithCluster:@"Fan Control"
                                                             attribute:@"FanMode"
                                                                 value:value
                                                              endpoint:(int)[self fanEndpoint]
                                                                 error:(error != nil ? error.localizedDescription : nil)];
        }
        if (error) {
            NSLog(@"Error reading fan mode: %@", error);
            return;
        }
        NSLog(@"Fan mode: %@", fanMode);
        self.lastReportedFanMode = fanMode;
        [self updateFanUIFromFanMode:fanMode];
    }];
}

- (void)subscribeToFanModeChanges {
    if (@available(iOS 16.4, *)) {
        MTRSubscribeParams *subscribeParams = [[MTRSubscribeParams alloc] initWithMinInterval:@2 maxInterval:@5];
        subscribeParams.replaceExistingSubscriptions = NO;

        if (self.activityLogHelper != nil && !self.didLogFanModeSubscriptionStarted) {
            self.didLogFanModeSubscriptionStarted = YES;
            [self.activityLogHelper logClusterSubscriptionStartedWithCluster:@"Fan Control"
                                                                   attribute:@"FanMode"
                                                                    endpoint:(int)[self fanEndpoint]];
        }

        __weak typeof(self) weakSelf = self;
        [self.deviceManager subscribeToFanModeWithParams:subscribeParams modeChangeHandler:^(NSNumber * _Nullable fanMode, NSError * _Nullable error) {
            if (error) {
                NSLog(@"Error in fan mode subscription: %@", error);
                return;
            }

            NSLog(@"Range Hood fan mode changed - mode: %@", fanMode);
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf updateFanUIFromFanMode:fanMode];
                [weakSelf logFanStateReceivedIfNeededForFanMode:fanMode];
            });
        }];
    }
}

- (void)readLightState {
    [self.deviceManager readLightStateWithCompletion:^(BOOL isOn, NSError * _Nullable error) {
        if (self.activityLogHelper != nil) {
            [self.activityLogHelper logClusterAttributeReadWithCluster:@"OnOff"
                                                             attribute:@"Light"
                                                                 value:isOn ? @"ON" : @"OFF"
                                                              endpoint:(int)[self lightEndpoint]
                                                                 error:(error != nil ? error.localizedDescription : nil)];
        }
        if (error) {
            NSLog(@"Error reading light state: %@", error);
            return;
        }
        NSLog(@"Light state: %@ (1=ON, 0=OFF)", @(isOn));
        [self updateLightButtonStates:isOn];
    }];
}

- (void)turnFanOn {
    if (self.activityLogHelper != nil) {
        [self.activityLogHelper logClusterCommandSentWithCluster:@"OnOff"
                                                         command:@"Fan ON"
                                                        endpoint:(int)[self fanEndpoint]
                                                         details:nil];
    }
    __weak typeof(self) weakSelf = self;
    [self.deviceManager turnFanOnWithCompletion:^(NSError * _Nullable error) {
        if (error) {
            if (weakSelf.activityLogHelper != nil) {
                [weakSelf.activityLogHelper logClusterCommandResponseWithCluster:@"OnOff"
                                                                         command:@"Fan ON"
                                                                        success:NO
                                                                          error:error.localizedDescription];
            }
            NSLog(@"Error turning fan on: %@", error);
            [weakSelf showAlertInfoPopup:[NSString stringWithFormat:@"Failed to turn fan on: %@", error.localizedDescription]];
            return;
        }

        [weakSelf.deviceManager readFanModeWithCompletion:^(NSNumber * _Nullable fanMode, NSError * _Nullable readError) {
            if (weakSelf.activityLogHelper != nil) {
                NSString *details = nil;
                if (fanMode != nil) {
                    details = [NSString stringWithFormat:@"State: %@", [RangeHoodDeviceManager fanStateDescriptionForFanMode:fanMode]];
                }
                [weakSelf.activityLogHelper logClusterCommandResponseWithCluster:@"OnOff"
                                                                         command:@"Fan ON"
                                                                        success:YES
                                                                          error:nil
                                                                        details:details];
            }
            NSLog(@"Fan turned on successfully");
            weakSelf.lastReportedFanMode = fanMode;
            [weakSelf updateFanUIFromFanMode:fanMode ?: @4];
        }];
    }];
}

- (void)turnFanOff {
    if (self.activityLogHelper != nil) {
        [self.activityLogHelper logClusterCommandSentWithCluster:@"OnOff"
                                                         command:@"Fan OFF"
                                                        endpoint:(int)[self fanEndpoint]
                                                         details:nil];
    }
    __weak typeof(self) weakSelf = self;
    [self.deviceManager turnFanOffWithCompletion:^(NSError * _Nullable error) {
        if (error) {
            if (weakSelf.activityLogHelper != nil) {
                [weakSelf.activityLogHelper logClusterCommandResponseWithCluster:@"OnOff"
                                                                         command:@"Fan OFF"
                                                                        success:NO
                                                                          error:error.localizedDescription];
            }
            NSLog(@"Error turning fan off: %@", error);
            [weakSelf showAlertInfoPopup:[NSString stringWithFormat:@"Failed to turn fan off: %@", error.localizedDescription]];
            return;
        }

        [weakSelf.deviceManager readFanModeWithCompletion:^(NSNumber * _Nullable fanMode, NSError * _Nullable readError) {
            if (weakSelf.activityLogHelper != nil) {
                NSString *details = nil;
                if (fanMode != nil) {
                    details = [NSString stringWithFormat:@"State: %@", [RangeHoodDeviceManager fanStateDescriptionForFanMode:fanMode]];
                }
                [weakSelf.activityLogHelper logClusterCommandResponseWithCluster:@"OnOff"
                                                                         command:@"Fan OFF"
                                                                        success:YES
                                                                          error:nil
                                                                        details:details];
            }
            NSLog(@"Fan turned off successfully");
            weakSelf.lastReportedFanMode = fanMode ?: @0;
            [weakSelf updateFanUIFromFanMode:fanMode ?: @0];
        }];
    }];
}

- (void)turnLightOn {
    if (self.activityLogHelper != nil) {
        [self.activityLogHelper logClusterCommandSentWithCluster:@"OnOff"
                                                         command:@"Light ON"
                                                        endpoint:(int)[self lightEndpoint]
                                                         details:nil];
    }
    [self.deviceManager turnLightOnWithCompletion:^(NSError * _Nullable error) {
        if (self.activityLogHelper != nil) {
            [self.activityLogHelper logClusterCommandResponseWithCluster:@"OnOff"
                                                                 command:@"Light ON"
                                                                success:(error == nil)
                                                                  error:(error != nil ? error.localizedDescription : nil)];
        }
        if (error) {
            NSLog(@"Error turning light on: %@", error);
            [self showAlertInfoPopup:[NSString stringWithFormat:@"Failed to turn light on: %@", error.localizedDescription]];
        } else {
            NSLog(@"Light turned on successfully");
            [self updateLightButtonStates:YES];
        }
    }];
}

- (void)turnLightOff {
    if (self.activityLogHelper != nil) {
        [self.activityLogHelper logClusterCommandSentWithCluster:@"OnOff"
                                                         command:@"Light OFF"
                                                        endpoint:(int)[self lightEndpoint]
                                                         details:nil];
    }
    [self.deviceManager turnLightOffWithCompletion:^(NSError * _Nullable error) {
        if (self.activityLogHelper != nil) {
            [self.activityLogHelper logClusterCommandResponseWithCluster:@"OnOff"
                                                                 command:@"Light OFF"
                                                                success:(error == nil)
                                                                  error:(error != nil ? error.localizedDescription : nil)];
        }
        if (error) {
            NSLog(@"Error turning light off: %@", error);
            [self showAlertInfoPopup:[NSString stringWithFormat:@"Failed to turn light off: %@", error.localizedDescription]];
        } else {
            NSLog(@"Light turned off successfully");
            [self updateLightButtonStates:NO];
        }
    }];
}

#pragma mark - Device Status Persistence

- (void)saveDeviceStatus:(NSString *)connected {
    NSUInteger index = [self.rangeHoodDeviceList indexOfObjectPassingTest:^BOOL(NSDictionary *item, NSUInteger idx, BOOL *stop) {
        return [[item objectForKey:@"nodeId"] intValue] == self.nodeId.intValue;
    }];

    if (index != NSNotFound && self.rangeHoodDeviceList.count > 0) {
        NSMutableDictionary *deviceDic = [[NSMutableDictionary alloc] init];
        [deviceDic setObject:[self.rangeHoodDeviceList[index] valueForKey:@"deviceType"] forKey:@"deviceType"];
        [deviceDic setObject:[self.rangeHoodDeviceList[index] valueForKey:@"nodeId"] forKey:@"nodeId"];
        [deviceDic setObject:@1 forKey:@"endPoint"];
        [deviceDic setObject:connected forKey:@"isConnected"];
        [deviceDic setObject:[self.rangeHoodDeviceList[index] valueForKey:@"title"] forKey:@"title"];
        [deviceDic setObject:@"false" forKey:@"isBinded"];
        [deviceDic setObject:@"" forKey:@"connectedToDeviceType"];
        [deviceDic setObject:@"" forKey:@"connectedToDeviceName"];
        [deviceDic setObject:@"" forKey:@"connectedToNodeId"];
        NSString *commissioningTransport = [self.rangeHoodDeviceList[index] valueForKey:@"commissioningTransport"];
        if (commissioningTransport.length == 0 && self.commissioningTransport.length > 0) {
            commissioningTransport = self.commissioningTransport;
        }
        if (commissioningTransport.length == 0) {
            commissioningTransport = @"Wi-Fi";
        }
        [deviceDic setObject:commissioningTransport forKey:@"commissioningTransport"];
        self.commissioningTransport = commissioningTransport;

        [self.rangeHoodDeviceList replaceObjectAtIndex:index withObject:deviceDic];
        [[NSUserDefaults standardUserDefaults] setObject:self.rangeHoodDeviceList forKey:@"saved_list"];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }

    [SVProgressHUD dismiss];
    
    if ([connected isEqualToString:@"0"]) {
        [SILMatterClusterActivityLogSupport logDisconnectedWithHelper:self.activityLogHelper
                                                               nodeId:self.nodeId
                                                               reason:@"Device is offline"];
        [self showAlertPopup:@"Device is offline, Please check the device connectivity."];
    }
}

#pragma mark - Alerts

- (void)showAlertPopup:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Alert"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction *ok = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.navigationController popViewControllerAnimated:YES];
        });
    }];
    [alert addAction:ok];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showAlertInfoPopup:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Alert"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];

    UIAlertAction *ok = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil];
    [alert addAction:ok];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - IBAction

- (IBAction)fanOnAction:(id)sender {
    [self turnFanOn];
}

- (IBAction)fanOffAction:(id)sender {
    [self turnFanOff];
}

- (IBAction)lightOnAction:(id)sender {
    [self turnLightOn];
}

- (IBAction)lightOffAction:(id)sender {
    [self turnLightOff];
}

@end
