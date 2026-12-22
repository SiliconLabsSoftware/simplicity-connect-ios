//
//  SILConnectedLightingViewController.m
//  SiliconLabsApp
//
//  Created by jamaal.sedayao on 10/31/17.
//  Copyright © 2017 SiliconLabs. All rights reserved.
//

#import "SILConnectedLightingViewController.h"
#import "SILCentralManager.h"
#import <CoreBluetooth/CoreBluetooth.h>
#import "SILConstants.h"
#import "SILApp.h"
#import <SVProgressHUD/SVProgressHUD.h>
#import "BlueGecko-Swift.h"

typedef NS_ENUM(int, SILLightState) {
    SILConnectedDeviceStateOff = 0,
    SILConnectedDeviceStateOn = 1
};

typedef NS_ENUM(int, SILSwitchSource) {
    SILConnectedDeviceSwitchSourceBluetooth = 0,
    SILConnectedDeviceSwitchSourceZigbeeOrConnectOrProprietary = 1,
    SILConnectedDeviceSwitchSourceLightBoard = 2,
};

#define IS_IOS10_OR_LATER ([[[UIDevice currentDevice] systemVersion] floatValue] >= 10.0)

NSString * const SILLightEventOn = @"Light On";
NSString * const SILLightEventOff = @"Light Off";
NSString * const SILLockEventOn = @"Lock";
NSString * const SILLockEventOff = @"Unlock";

@interface SILConnectedLightingViewController () <CBPeripheralDelegate, UIGestureRecognizerDelegate> {
    NSTimer *scheduleReadTimer;
    BOOL isConnected;
    BOOL isDMPConnect;
    BOOL isDMPThread;
    BOOL isDMPZigbee;
    BOOL isDMPSideWalk;
    BOOL isDMPAWSIoT;
    CBCharacteristic *lightStateCharacteristic;
    CBCharacteristic *switchSourceCharacteristic;
    CBCharacteristic *sourceAddressCharacteristic;
    SILLightState lightState;
}

@property (weak, nonatomic) IBOutlet UIView *contentView;
@property (weak, nonatomic) IBOutlet UIImageView *lightStateImageView;
@property (weak, nonatomic) IBOutlet UIImageView *lastEventSourceImageView;
@property (weak, nonatomic) IBOutlet UILabel *lastEventSourceNameLabel;
@property (weak, nonatomic) IBOutlet UILabel *lastEventStateLabel;
@property (weak, nonatomic) IBOutlet UILabel *lastEventSourceLabel;
@property (weak, nonatomic) IBOutlet UIView *lastEventImageContentView;
@property (strong, nonatomic) UISelectionFeedbackGenerator *feedbackGenerator;
@property (nonatomic, strong) CBCentralManager *bluetoothManager;
@property (weak, nonatomic) IBOutlet UILabel *pressTheIconToggleLbl;
@property (nonatomic, strong) SILConnectedDeviceActivityLogHelper *activityLogHelper;
@property (assign, nonatomic) BOOL didTearDown;
@property (assign, nonatomic) BOOL isExitingIntentionally;

@end

@implementation SILConnectedLightingViewController

- (uint8_t)byteFromData:(NSData *)data {
    uint8_t byte = -1;
    int size = sizeof(uint8_t);
    if (sizeof(data) >= size) {
        [data getBytes:&byte length:size];
    }
    return byte;
}

- (NSString *)hexStringForData:(NSData *)value {
    NSMutableString * const hexString = [[NSMutableString alloc] initWithString:@""];
    const unsigned char *valueBuffer = value.bytes;
    
    for (long index = value.length - 1; index >= 0; --index) {
        [hexString appendFormat:@"%02lX", (unsigned long)valueBuffer[index]];
        
        if (index - 1 >= 0) {
            [hexString appendString:@":"];
        }
    }
    
    return [hexString copy];
}

- (void)updateLightStateImageViewWithData:(NSData *)data {
    NSString *imageName = @"";
    NSString *nameStr = @"";
    uint8_t byte = [self byteFromData:data];
    switch (byte) {
            //lockOpen_icon
        case SILConnectedDeviceStateOn: {
            NSLog(@"Light State On");
//            self.lightStateImageView.image = [UIImage imageNamed:@"lightOn"];
//            self.lastEventStateLabel.text = SILLightEventOn;
//            lightState = SILConnectedDeviceStateOn;
            if (isDMPAWSIoT){
                imageName = @"dmp_lockClose";
                nameStr = SILLockEventOn;
            }else{
                imageName = @"lightOn";
                nameStr = SILLightEventOn;
            }
            self.lightStateImageView.image = [UIImage imageNamed:imageName];
            self.lastEventStateLabel.text = nameStr;
            lightState = SILConnectedDeviceStateOn;
            break;
        }
        case SILConnectedDeviceStateOff:
            NSLog(@"Light State Off");
//            self.lightStateImageView.image = [UIImage imageNamed:@"lightOff"];
//            self.lastEventStateLabel.text = SILLightEventOff;
//            lightState = SILConnectedDeviceStateOff;
            if (isDMPAWSIoT){
                imageName = @"dmp_lockOpen";
                nameStr = SILLockEventOff;
            }else{
                imageName = @"lightOff";
                nameStr = SILLightEventOff;
            }
            self.lightStateImageView.image = [UIImage imageNamed:imageName];
            self.lastEventStateLabel.text = nameStr;
            lightState = SILConnectedDeviceStateOff;
            break;
        default:
            break;
    }
}
//Hear need to be change
- (void)updateSourceImageViewWithData:(NSData *)data {
    uint8_t byte = [self byteFromData:data];
    switch (byte) {
        case SILConnectedDeviceSwitchSourceBluetooth:
            NSLog(@"Source Bluetooth");
            self.lastEventSourceImageView.image = [UIImage imageNamed:@"iconBluetooth"];
            self.lastEventSourceNameLabel.text = @"Bluetooth";
            [self.lastEventImageContentView setHidden:NO];
            break;
        case SILConnectedDeviceSwitchSourceZigbeeOrConnectOrProprietary: {
            NSString *imageName = nil;
            NSString *typeName = @"";
            
            if (isDMPConnect) {
                NSLog(@"Source Connect");
                imageName = @"iconBleConnect";
                typeName = @"Connect";
            } else if (isDMPThread) {
                NSLog(@"Source Thread");
                imageName = @"iconThread";
                typeName = @"Thread";
            } else if (isDMPZigbee) {
                NSLog(@"Source Zigbee");
                imageName = @"iconZigbee";
                typeName = @"Zigbee";
            }else if (isDMPAWSIoT) {
                NSLog(@"Source AWS MQTT");
                imageName = @"aws_iot";
                typeName = @"AWS MQTT";
            }else if (isDMPSideWalk){
                NSLog(@"Source Amazon Sidewalk");
                imageName = @"aws_sidewalk_icon";
                typeName = @"Amazon Sidewalk";
            }else {
                NSLog(@"Source Proprietary");
                imageName = @"iconProprietary";
                typeName = @"Proprietary";
            }
            self.lastEventSourceImageView.image = [UIImage imageNamed:imageName];
            self.lastEventSourceNameLabel.text = typeName;
            [self.lastEventImageContentView setHidden:NO];
            [self scheduleRecoveryRead];
            break;
        }
        case SILConnectedDeviceSwitchSourceLightBoard:
            NSLog(@"Source LightBoard");
            self.lastEventSourceImageView.image = nil;
            self.lastEventSourceNameLabel.text = @"Local control";
            [self.lastEventImageContentView setHidden:YES];
            [self scheduleRecoveryRead];
            break;
        default:
            break;
    }
}

- (void)updateSourceAddressLabelWithData:(NSData *)data {
    char allZeroes[] = {0,0,0,0,0,0,0,0};
    NSData *badData = [NSData dataWithBytes:allZeroes length:sizeof(allZeroes)];
    if ([data isEqual: badData]) {
        self.lastEventSourceLabel.text = @"Unknown";
    } else {
        self.lastEventSourceLabel.text = [self hexStringForData:data];
    }
}

// DMP is unable to handle rapid toggling of the light state from a zigbee/button
// For the app to display the correct light state, schedule an explicit read of the light state characteristic
// 0.8s after the last status change from zigbee/button
- (void)scheduleRecoveryRead {
    [scheduleReadTimer invalidate];
    scheduleReadTimer = nil;
    scheduleReadTimer = [NSTimer scheduledTimerWithTimeInterval:0.8f
                                                         target:self
                                                       selector:@selector(readLightStateCharacteristic)
                                                       userInfo:nil
                                                        repeats:NO];
    
}

- (void)readLightStateCharacteristic {
    NSLog(@"recovery read");
    if (lightStateCharacteristic != nil) {
        [self.activityLogHelper logReadRequestForCharacteristic:lightStateCharacteristic];
        [self.connectedPeripheral readValueForCharacteristic:lightStateCharacteristic];
    }
    scheduleReadTimer = nil;
}

#pragma mark - Action

- (void)didTapLightStateImageView {
    NSLog(@"did tap light state imageView");
    uint8_t bytesOff[1] = {0x00};
    uint8_t bytesOn[1] = {0x01};
    NSData *data;
    if (lightState == SILConnectedDeviceStateOff) {
        data = [NSData dataWithBytes:bytesOn length:sizeof(bytesOn)];
    } else {
        data = [NSData dataWithBytes:bytesOff length:sizeof(bytesOff)];
    }
    if (lightStateCharacteristic != nil) {
        [self.activityLogHelper logWriteRequestForCharacteristic:lightStateCharacteristic data:data];
        [self.connectedPeripheral writeValue:data forCharacteristic:lightStateCharacteristic
                                        type:CBCharacteristicWriteWithResponse];
    }
    [self generateHapticFeedback];
}

- (void)generateHapticFeedback {
    if (!IS_IOS10_OR_LATER) { return; }
    [self.feedbackGenerator prepare];
    [self.feedbackGenerator selectionChanged];
}

- (IBAction)didTapBackButton:(id)sender {
    [self exitDemoFromUserBackAction];
}

#pragma mark - Activity Log

- (void)setupActivityLogBarButton {
    UIBarButtonItem *barButton = [[UIBarButtonItem alloc] initWithImage:[UIImage imageNamed:@"logsIcon"]
                                                                  style:UIBarButtonItemStylePlain
                                                                 target:self
                                                                 action:@selector(activityLogBarButtonTapped:)];
    self.navigationItem.rightBarButtonItem = barButton;
}

- (void)activityLogBarButtonTapped:(UIBarButtonItem *)sender {
    [self openActivityLog];
}

- (void)openActivityLog {
    SILDemoActivityLogViewController *logViewController = [SILDemoActivityLogViewController makeCurrentSessionViewController];
    [self.navigationController pushViewController:logViewController animated:YES];
}

- (BOOL)isPeripheralCurrentlyConnected {
    return self.connectedPeripheral != nil && self.connectedPeripheral.state == CBPeripheralStateConnected;
}

- (void)tearDownWithEndReason:(NSString *)endReason disconnect:(BOOL)disconnect {
    if (self.didTearDown) {
        return;
    }
    self.didTearDown = YES;

    NSString *deviceName = self.connectedPeripheral.name ?: @"Device";

    if ([endReason isEqualToString:@"bluetooth_disabled"]) {
        [self.activityLogHelper logBluetoothDisabled];
    } else if (disconnect && [self isPeripheralCurrentlyConnected]) {
        [self.activityLogHelper logDemoStoppedWithDeviceName:deviceName];
        [self disconnectPeripheral];
    }

    [self.activityLogHelper endSessionWithReason:endReason];
}

- (void)exitDemoFromUserBackAction {
    self.isExitingIntentionally = YES;

    NSString *deviceName = self.connectedPeripheral.name ?: @"Device";
    BOOL wasConnected = [self isPeripheralCurrentlyConnected];
    __weak typeof(self) weakSelf = self;
    UIViewController *demoHome = [self demoHomeViewController];

    if (wasConnected) {
        [SVProgressHUD showErrorWithStatus:@"Disconnecting Connected Device..."];
    }

    [self tearDownWithEndReason:@"user_exit" disconnect:YES];

    void (^finishExit)(void) = ^{
        [SVProgressHUD dismiss];
        if (wasConnected && demoHome != nil) {
            NSString *message = [NSString stringWithFormat:@"%@ disconnected.", deviceName];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [demoHome showToastWithMessage:message
                                     toastType:ToastTypeDisconnectionError
                                    completion:^{}];
            });
        }
    };

    if (wasConnected) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf popToDemoHome];
            finishExit();
        });
    } else {
        [self popToDemoHome];
        finishExit();
    }
}

- (void)leftAlignedTitleBackAction {
    [self exitDemoFromUserBackAction];
}

- (UIViewController *)demoHomeViewController {
    for (UIViewController *viewController in self.navigationController.viewControllers) {
        if ([viewController isKindOfClass:[SILAppSelectionViewController class]]) {
            return viewController;
        }
    }
    return nil;
}

- (void)handleUnexpectedDeviceDisconnect {
    if (self.didTearDown || self.isExitingIntentionally) {
        return;
    }

    [self.activityLogHelper logDisconnected];
    [self tearDownWithEndReason:@"device_disconnected" disconnect:NO];
    [self disconnectPeripheral];
    [self popToDemoHome];
}

- (void)popToDemoHome {
    UINavigationController *navigationController = self.navigationController;
    if (navigationController == nil) {
        return;
    }

    UIViewController *demoHome = [self demoHomeViewController];
    if (demoHome != nil) {
        [navigationController popToViewController:demoHome animated:YES];
        return;
    }

    NSUInteger selfIndex = [navigationController.viewControllers indexOfObject:self];
    if (selfIndex != NSNotFound && selfIndex > 0) {
        [navigationController popToViewController:navigationController.viewControllers[selfIndex - 1] animated:YES];
    } else {
        [navigationController popViewControllerAnimated:YES];
    }
}

#pragma mark - UIViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Light";
    self.feedbackGenerator = [[UISelectionFeedbackGenerator alloc] init];
    
    SILDiscoveredPeripheral *discoveredPeripheral = [self.centralManager discoveredPeripheralForPeripheral:self.connectedPeripheral];
    isDMPConnect = discoveredPeripheral.isDMPConnectedDeviceConnect;
    isDMPThread = discoveredPeripheral.isDMPConnectedDeviceThread;
    isDMPZigbee = discoveredPeripheral.isDMPConnectedDeviceZigbee;
    isDMPSideWalk = discoveredPeripheral.isDMPConnectedDeviceSidewalk;
    isDMPAWSIoT = discoveredPeripheral.isDMPConnectedDeviceAWSIoT;

    self.activityLogHelper = [[SILConnectedDeviceActivityLogHelper alloc] init];
    [self.activityLogHelper configureFromDiscoveredPeripheral:discoveredPeripheral];
    [self.activityLogHelper startSession];
    if (self.enteredFromWifiCommissioning) {
        [self.activityLogHelper logWifiCommissioningCompletedWithAccessPointName:self.wifiCommissioningAccessPointName];
    }
    [self.activityLogHelper logDemoStartedWithDeviceName:self.connectedPeripheral.name ?: @"Unknown"];

    UITapGestureRecognizer *tapGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTapLightStateImageView)];
    tapGesture.numberOfTapsRequired = 1;
    [self.lightStateImageView addGestureRecognizer:tapGesture];
    self.lightStateImageView.userInteractionEnabled = YES;
    
    self.contentView.layer.cornerRadius = 16;
    [self.contentView addShadow];
    
   // [self setLeftAlignedTitle:@"Connected Lighting"];
    [self setLeftAlignedTitle:@"Connected Device"];

    [self.lastEventImageContentView setHidden:YES];
    
    if (isDMPAWSIoT) {
        self.lightStateImageView.image = [UIImage imageNamed:@"dmp_lockClose"];
        _pressTheIconToggleLbl.text = @"Press the lock icon to toggle lock";
    }else{
        self.lightStateImageView.image = [UIImage imageNamed:@"lightOn"];
        _pressTheIconToggleLbl.text = @"Press the bulb icon to toggle light";
    }
    
    if(!self.bluetoothManager) {
        NSDictionary *options = @{CBCentralManagerOptionShowPowerAlertKey: @NO};
        self.bluetoothManager = [[CBCentralManager alloc] initWithDelegate: self queue:nil options:options];
    }

    [self setupActivityLogBarButton];
}

- (void)dealloc {
    [self stopObservingCentralManagerNotifications];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        self.contentView.layer.shadowPath = [[UIBezierPath bezierPathWithRoundedRect:self.contentView.bounds cornerRadius:16] CGPath];
    });
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self observeCentralManagerNotifications];
    [self preparePeripheral];
    self.navigationController.interactivePopGestureRecognizer.delegate = self;
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if ([self isMovingFromParentViewController] || [self isBeingDismissed]) {
        [self tearDownWithEndReason:@"user_exit" disconnect:YES];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self addRedLineBelowNavigationBar];
    [self.navigationController.tabBarController hideTabBarAndUpdateFrames];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.navigationController.tabBarController showTabBarAndUpdateFrames];
}

#pragma mark - Central Manager Notifications

- (void)observeCentralManagerNotifications {
    [self stopObservingCentralManagerNotifications];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleCentralManagerDisconnectNotification:)
                                                 name:SILCentralManagerDidDisconnectPeripheralNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleThunderboardDeviceDisconnectNotification:)
                                                 name:@"thunderboardDviceDisconnect"
                                               object:nil];
}

- (void)stopObservingCentralManagerNotifications {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:SILCentralManagerDidDisconnectPeripheralNotification
                                                  object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:@"thunderboardDviceDisconnect"
                                                  object:nil];
}

- (void)handleCentralManagerDisconnectNotification:(NSNotification *)notification {
    CBPeripheral *disconnectedPeripheral = notification.userInfo[SILCentralManagerPeripheralKey];
    if (disconnectedPeripheral != nil &&
        self.connectedPeripheral != nil &&
        ![disconnectedPeripheral.identifier isEqual:self.connectedPeripheral.identifier]) {
        return;
    }
    [self handleUnexpectedDeviceDisconnect];
}

- (void)handleThunderboardDeviceDisconnectNotification:(NSNotification *)notification {
    [self handleUnexpectedDeviceDisconnect];
}

#pragma mark - Bluetooth

- (void)preparePeripheral {
    if ([self.connectedPeripheral state] == CBPeripheralStateConnected) {
        isConnected = YES;
        self.connectedPeripheral.delegate = self;
        [self.activityLogHelper logConnectedWithDeviceName:self.connectedPeripheral.name ?: @"Unknown"];
        if ([self.connectedPeripheral services].count > 0) {
            if (isDMPAWSIoT) {
                NSLog(@"connectedPeripheral services ==== %@", self.centralManager.serviceUUIDs);
                [self.activityLogHelper logDiscoverServicesRequest];
                [self.connectedPeripheral discoverServices:self.centralManager.serviceUUIDs];
            }else{
                [self.activityLogHelper logDiscoverCharacteristicsRequestWithServices:self.connectedPeripheral.services];
                [self discoverPeripheralCharacteristicsForServices];
            }
        } else {
            NSLog(@"connectedPeripheral services ==== %@", self.centralManager.serviceUUIDs);
            [self.activityLogHelper logDiscoverServicesRequest];
            [self.connectedPeripheral discoverServices:self.centralManager.serviceUUIDs];
        }
    } else if ([self.connectedPeripheral state] == CBPeripheralStateDisconnected) {
        [self disconnectPeripheral];
    } else {
        NSLog(@"The app has entered an unhandled state, returning to menu.");
        [self.navigationController popViewControllerAnimated:YES];
    }
}

- (void)disconnectPeripheral {
    CBPeripheral *peripheral = self.connectedPeripheral;
    isConnected = NO;

    [self stopObservingCentralManagerNotifications];

    if (peripheral != nil) {
        if (switchSourceCharacteristic != nil) {
            [peripheral setNotifyValue:NO forCharacteristic:switchSourceCharacteristic];
        }
        if (lightStateCharacteristic != nil) {
            [peripheral setNotifyValue:NO forCharacteristic:lightStateCharacteristic];
        }
        if (sourceAddressCharacteristic != nil) {
            [peripheral setNotifyValue:NO forCharacteristic:sourceAddressCharacteristic];
        }
        peripheral.delegate = nil;
    }

    self.connectedPeripheral = nil;
    [self.centralManager disconnectConnectedPeripheral];
}

- (void)discoverPeripheralCharacteristicsForServices {
    for (CBService *service in self.connectedPeripheral.services) {
        [self.connectedPeripheral discoverCharacteristics:@[
                                                            [CBUUID UUIDWithString:SILCharacteristicNumberDMPLightState],
                                                            [CBUUID UUIDWithString:SILCharacteristicNumberDMPSwitchSource],
                                                            [CBUUID UUIDWithString:SILCharacteristicNumberDMPSourceAddress]
                                                            ]
                                               forService:service];
    }
}

#pragma mark - Central Manager status

- (void) showAlert: (NSString *) stateString {
    UIAlertAction* okButton = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault
                                handler:^(UIAlertAction * action) {
                                    [self popToDemoHome];
                                }];

    UIAlertController * alert = [UIAlertController alertControllerWithTitle:@"Bluetooth Disabled" message:stateString preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:okButton];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (central.state == CBManagerStatePoweredOff) {
        [self tearDownWithEndReason:@"bluetooth_disabled" disconnect:NO];
        [self disconnectPeripheral];
        [self showAlert:@"You will be redirected to the home screen. Turn on Bluetoooth to use Connected Lighting"];
    }
}

#pragma mark - CBPeripheralDelegate

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverServices:(NSError *)error {
    [self.activityLogHelper peripheral:peripheral didDiscoverServices:error];
    if (!error) {
        NSLog(@"didDiscoverService: %@", [peripheral services]);
        [self.activityLogHelper logDiscoverCharacteristicsRequestWithServices:peripheral.services];
        [self discoverPeripheralCharacteristicsForServices];
    } else {
        NSLog(@"didDiscoverServices error: %@", error);
    }
}

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverCharacteristicsForService:(CBService *)service error:(NSError *)error {
    [self.activityLogHelper peripheral:peripheral didDiscoverCharacteristicsForService:service error:error];
    if (!error) {
        NSLog(@"didDiscoverCharacteristicsForService: %@ characteristics: %@", [peripheral services], service.characteristics);
        for (CBCharacteristic *characteristic in service.characteristics) {
            if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberDMPLightState]]) {
                lightStateCharacteristic = characteristic;
            } else if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberDMPSwitchSource]]) {
                switchSourceCharacteristic = characteristic;
            } else if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberDMPSourceAddress]]) {
                sourceAddressCharacteristic = characteristic;
            }
            [self.activityLogHelper logReadRequestForCharacteristic:characteristic];
            [peripheral readValueForCharacteristic:characteristic];
            [peripheral setNotifyValue:YES forCharacteristic:characteristic];
        }
    } else {
        NSLog(@"didDiscoverCharacteristicsForService: %@ error: %@", service, error);
    }
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateValueForCharacteristic:(CBCharacteristic *)characteristic error:(NSError *)error {
    [self.activityLogHelper peripheral:peripheral didUpdateValueForCharacteristic:characteristic error:error];
    if (!error) {
        if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberDMPLightState]]) {
            NSLog(@"peripheral; didUpdateValueForLightStateCharacteristic: %@", [characteristic value]);
            [self updateLightStateImageViewWithData:[characteristic value]];
        } else if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberDMPSwitchSource]]) {
            NSLog(@"peripheral; didUpdateValueForSwitchSourceCharacteristic: %@", [characteristic value]);
            [self updateSourceImageViewWithData:[characteristic value]];
        } else if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberDMPSourceAddress]]) {
            NSLog(@"peripheral; didUpdateValueForSourceAddressCharacteristic: %@", [characteristic value]);
            [self updateSourceAddressLabelWithData:[characteristic value]];
        }
    } else {
        NSLog(@"didUpdateValueForCharacteristic: %@ error: %@", characteristic, error);
    }
}

- (void)peripheral:(CBPeripheral *)peripheral didWriteValueForCharacteristic:(CBCharacteristic *)characteristic error:(nullable NSError *)error{
    [self.activityLogHelper peripheral:peripheral didWriteValueForCharacteristic:characteristic error:error];
    NSLog(@"Write error: %@", error);
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateNotificationStateForCharacteristic:(CBCharacteristic *)characteristic error:(NSError *)error {
    [self.activityLogHelper peripheral:peripheral didUpdateNotificationStateForCharacteristic:characteristic error:error];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer == self.navigationController.interactivePopGestureRecognizer) {
        // Activity Log is pushed on top — allow a normal pop without tearing down the demo.
        if (self.navigationController.topViewController != self) {
            return YES;
        }
        [self exitDemoFromUserBackAction];
        return YES;
    }
    return NO;
}

@end
