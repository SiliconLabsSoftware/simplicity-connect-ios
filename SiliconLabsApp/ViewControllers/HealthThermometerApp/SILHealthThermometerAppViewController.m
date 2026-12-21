//
//  SILHealthThermometerAppViewController.m
//  SiliconLabsApp
//
//  Created by Colden Prime on 1/15/15.
//  Copyright (c) 2015 SiliconLabs. All rights reserved.
//

#import "SILHealthThermometerAppViewController.h"
#import "SILCentralManager.h"
#import "SILApp.h"
#import "SILTemperatureMeasurement.h"
#import "SILBarGraphCollectionViewCell.h"
#import <CoreBluetooth/CoreBluetooth.h>
#import "SILCollectionViewRightAlignedFlowLayout.h"
#import "UIColor+SILColors.h"
#import "SILThermometerSegmentedControl.h"
#import "WYPopoverController.h"
#import "WYPopoverController+SILHelpers.h"
#import <SVProgressHUD/SVProgressHUD.h>
#import "SILConstants.h"
#import "UIImage+SILImages.h"
#import "BlueGecko-Swift.h"

typedef NS_ENUM(NSInteger, SILThermometerUnitControlType) {
    SILThermometerUnitControlTypeFahenheit = 0,
    SILThermometerUnitControlTypeCelsius = 1,
};

@interface SILHealthThermometerAppViewController () <CBPeripheralDelegate, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, SILDeviceSelectionViewControllerDelegate, WYPopoverControllerDelegate, UIGestureRecognizerDelegate>

@property (strong, nonatomic) CBCharacteristic *temperatureMeasurementCharacteristic;
@property (strong, nonatomic) SILTemperatureMeasurement *recentTemperatureMeasurement;
@property (strong, nonatomic) NSMutableArray *temperatureMeasurements;
@property (strong, nonatomic) WYPopoverController *devicePopoverController;

@property (weak, nonatomic) IBOutlet UILabel *deviceNameLabel;
@property (weak, nonatomic) IBOutlet UILabel *recentTemperatureLabel;
@property (weak, nonatomic) IBOutlet UILabel *recentTemperatureDecimalLabel;
@property (weak, nonatomic) IBOutlet UILabel *recentTimeLabel;
@property (weak, nonatomic) IBOutlet UILabel *recentTypeLabel;
@property (weak, nonatomic) IBOutlet UICollectionView *measurementCollectionView;
@property (weak, nonatomic) IBOutlet UIView *aboveSpaceAreaView;
@property (weak, nonatomic) IBOutlet SILThermometerSegmentedControl *typeControl;
@property (assign, nonatomic) BOOL isConnected;
@property (weak, nonatomic) IBOutlet UIStackView *presentationSpace;
@property (nonatomic, strong) CBCentralManager *bluetoothManager;
@property (nonatomic, strong) SILHealthThermometerActivityLogHelper *activityLogHelper;
@property (assign, nonatomic) BOOL didTearDown;

@end

@implementation SILHealthThermometerAppViewController

- (void)clearData {
    self.recentTemperatureMeasurement = nil;
    [self.temperatureMeasurements removeAllObjects];

    [self reloadData];
}

- (BOOL)displayInFahrenheit {
    return self.typeControl.selectedIndex == SILThermometerUnitControlTypeFahenheit;
}

- (void)setRecentTemperatureMeasurement:(SILTemperatureMeasurement *)recentTemperatureMeasurement {
    _recentTemperatureMeasurement = recentTemperatureMeasurement;

    [self updateRecentMeasurement];
}

- (void)setRecentTemperatureMeasurementType:(SILTemperatureMeasurement *)recentTemperatureMeasurement {
    _recentTemperatureMeasurement = recentTemperatureMeasurement;
    [self updateRecentMeasurementType];
}

- (void)addTemperatureMeasurement:(SILTemperatureMeasurement *)temperatureMeasurement animated:(BOOL)animated {
    if (self.temperatureMeasurements.count == 0) {
        [self.temperatureMeasurements addObject:temperatureMeasurement];
    } else {
        [self.temperatureMeasurements insertObject:temperatureMeasurement atIndex:0];
    }

    if (animated) {
        NSIndexPath *newIndexPath = [NSIndexPath indexPathForRow:0 inSection:0];
        [self.measurementCollectionView insertItemsAtIndexPaths:@[newIndexPath]];
      [self.measurementCollectionView scrollToItemAtIndexPath:newIndexPath
                                               atScrollPosition:UICollectionViewScrollPositionRight
                                                       animated:YES];
    } else {
        [self.measurementCollectionView reloadData];
    }
}

#pragma mark - Presentation

- (void)presentDeviceSelectionViewController:(BOOL)animated {
    SILDeviceSelectionViewModel *viewModel = [[SILDeviceSelectionViewModel alloc] initWithAppType:self.app];
    SILDeviceSelectionViewController *selectionViewController = [[SILDeviceSelectionViewController alloc] initWithDeviceSelectionViewModel:viewModel];
    selectionViewController.centralManager = self.centralManager;
    selectionViewController.delegate = self;

    self.devicePopoverController = [WYPopoverController sil_presentCenterPopoverWithContentViewController:selectionViewController
                                                                                 presentingViewController:self
                                                                                                 delegate:self
                                                                                                 animated:YES];
}

#pragma mark - Button Actions

- (IBAction)typeControlWasTapped:(id)sender {
     [self reloadData];
}

#pragma mark - Setup

- (void)setup {
    [self setupDeviceInfo];
    [self setupTypeControl];
    [self setupMeasurementCollectionView];
    [self setupActivityLogBarButton];
    [self updateRecentMeasurement];
}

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

    NSString *deviceName = self.connectedPeripheral.name ?: self.deviceNameLabel.text;
    if (deviceName.length == 0) {
        deviceName = @"Device";
    }

    if ([endReason isEqualToString:@"bluetooth_disabled"]) {
        [self.activityLogHelper logBluetoothDisabled];
    } else if (disconnect && [self isPeripheralCurrentlyConnected]) {
        [self.activityLogHelper logDemoStoppedWithDeviceName:deviceName];
        [self disconnectPeripheral];
    }

    [self.activityLogHelper endSessionWithReason:endReason];
}

- (void)exitDemoFromUserBackAction {
    NSString *deviceName = self.connectedPeripheral.name ?: self.deviceNameLabel.text;
    if (deviceName.length == 0) {
        deviceName = @"Device";
    }

    BOOL wasConnected = [self isPeripheralCurrentlyConnected];
    UINavigationController *navigationController = self.navigationController;
    __weak UINavigationController *weakNavigationController = navigationController;
    NSArray<UIViewController *> *viewControllers = navigationController.viewControllers;
    NSUInteger selfIndex = [viewControllers indexOfObject:self];
    UIViewController *destinationViewController = (selfIndex != NSNotFound && selfIndex > 0) ? viewControllers[selfIndex - 1] : nil;

    if (wasConnected) {
        [SVProgressHUD showErrorWithStatus:@"Disconnecting Thermometer..."];
    }

    [self tearDownWithEndReason:@"user_exit" disconnect:YES];

    void (^finishExit)(void) = ^{
        [SVProgressHUD dismiss];
        if (wasConnected && destinationViewController != nil) {
            NSString *message = [NSString stringWithFormat:@"%@ disconnected.", deviceName];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [destinationViewController showToastWithMessage:message
                                                      toastType:ToastTypeDisconnectionError
                                                     completion:^{}];
            });
        }
    };

    if (wasConnected) {
        // Allow the disconnect to propagate before the central manager loses scope.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakNavigationController popViewControllerAnimated:YES];
            finishExit();
        });
    } else {
        [navigationController popViewControllerAnimated:YES];
        finishExit();
    }
}

- (void)leftAlignedTitleBackAction {
    [self exitDemoFromUserBackAction];
}

- (void)setupDeviceInfo {
    self.deviceNameLabel.text = self.connectedPeripheral.name;
}

- (void)setupTypeControl {
    [self.typeControl addTarget:self action:@selector(typeControlWasTapped:) forControlEvents:UIControlEventValueChanged];

    if ((UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad)) {
        self.typeControl.firstSegmentLabel.text = @"F";
        self.typeControl.secondSegmentLabel.text = @"C";

        self.typeControl.selectedTextColor = [UIColor whiteColor];
        self.typeControl.unselectedTextColor = [UIColor whiteColor];
        self.typeControl.selectedIndicatorColor = [UIColor appPrimaryBrand];
        self.typeControl.unselectedIndicatorColor = [UIColor sil_silverColor];

        self.typeControl.firstSegmentIndicatorView.layer.cornerRadius = self.typeControl.firstSegmentIndicatorView.frame.size.width * 0.5;
        self.typeControl.secondSegmentIndicatorView.layer.cornerRadius = self.typeControl.firstSegmentIndicatorView.frame.size.width * 0.5;
    } else {
        self.typeControl.firstSegmentLabel.text = @"ºF";
        self.typeControl.secondSegmentLabel.text = @"ºC";

        self.typeControl.selectedTextColor = [UIColor appPrimaryBrand];
        self.typeControl.unselectedTextColor = [UIColor sil_silverColor];
        self.typeControl.selectedIndicatorColor = [UIColor appPrimaryBrand];
        self.typeControl.unselectedIndicatorColor = [UIColor sil_silverColor];
    }
}

- (void)setupMeasurementCollectionView {
    if ([self.measurementCollectionView.collectionViewLayout isKindOfClass:[UICollectionViewFlowLayout class]]) {
        UICollectionViewFlowLayout *flowLayout = (UICollectionViewFlowLayout *)self.measurementCollectionView.collectionViewLayout;
        flowLayout.minimumInteritemSpacing = 0;
        flowLayout.minimumLineSpacing = 0;
        flowLayout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    }
    self.measurementCollectionView.contentInset = UIEdgeInsetsMake(0,
                                                                   0,
                                                                   0,
                                                                   (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) ? 18 : 5);
    [self.measurementCollectionView registerNib:[UINib nibWithNibName:NSStringFromClass([SILBarGraphCollectionViewCell class]) bundle:nil]
                     forCellWithReuseIdentifier:NSStringFromClass([SILBarGraphCollectionViewCell class])];
}

- (void)reloadData {
    [self.measurementCollectionView reloadData];
    [self updateRecentMeasurement];
}

- (void)updateRecentMeasurement {
    if (self.recentTemperatureMeasurement) {
        float value = self.displayInFahrenheit ? [self.recentTemperatureMeasurement valueInFahrenheit] : [self.recentTemperatureMeasurement valueInCelsius];
        NSString *valueString = [NSString stringWithFormat:@"%.1f", value];
        NSArray *components = [valueString componentsSeparatedByString:@"."];
        if (components.count >= 2) {
            self.recentTemperatureLabel.text = components[0];
            self.recentTemperatureDecimalLabel.text = components[1];
        } else if (components.count == 1) {
            self.recentTemperatureLabel.text = components[0];
            self.recentTemperatureDecimalLabel.text = @"0";
        } else {
            self.recentTemperatureLabel.text = @"0";
            self.recentTemperatureDecimalLabel.text = @"0";
        }

        if (self.recentTemperatureMeasurement.measurementDate) {
            NSDateFormatter *dateFormat = [[NSDateFormatter alloc] init];
            [dateFormat setDateFormat:@"HH:mm"];
            self.recentTimeLabel.text = [dateFormat stringFromDate:self.recentTemperatureMeasurement.measurementDate];
        } else {
            self.recentTimeLabel.text = @"N/A";
        }
        
//        self.recentTypeLabel.text = SILTemperatureTypeDisplayName(self.recentTemperatureMeasurement.temperatureType);
    } else {
        self.recentTemperatureLabel.text = @"0";
        self.recentTemperatureDecimalLabel.text = @"0";
        self.recentTimeLabel.text = @"N/A";
        self.recentTypeLabel.text = @"N/A";
    }
}

- (void)updateRecentMeasurementType {
    if (self.recentTemperatureMeasurement) {
        self.recentTypeLabel.text = SILTemperatureTypeDisplayName(self.recentTemperatureMeasurement.temperatureType);
    } else {
        self.recentTypeLabel.text = @"N/A";
    }
}

#pragma mark - UIViewController

- (void)disconnectedAndPop {
    [self exitDemoFromUserBackAction];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    [self setup];
    self.temperatureMeasurements = [NSMutableArray array];
    [self setLeftAlignedTitle:@"Health Thermometer"];

    self.activityLogHelper = [[SILHealthThermometerActivityLogHelper alloc] init];
    [self.activityLogHelper startSession];
    
    if(!self.bluetoothManager) {
        NSDictionary *options = @{CBCentralManagerOptionShowPowerAlertKey: @NO};
        self.bluetoothManager = [[CBCentralManager alloc] initWithDelegate: self queue:nil options:options];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    
    [self registerForBluetoothControllerNotifications];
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

- (void)dealloc {
    [self unregisterForBluetoothControllerNotifications];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer
{
    if ([gestureRecognizer isEqual: self.navigationController.interactivePopGestureRecognizer]) {
        [self tearDownWithEndReason:@"user_exit" disconnect:YES];
        return TRUE;
    }
    return FALSE;
}

#pragma mark - Bluetooth

- (void)disconnectPeripheral {
    self.isConnected = NO;
    [self unregisterForBluetoothControllerNotifications];
    self.connectedPeripheral.delegate = nil;
    self.temperatureMeasurementCharacteristic = nil;
    self.connectedPeripheral = nil;
    [self.centralManager disconnectConnectedPeripheral];
}

- (void)resetConnectedPeripheralData {
    self.deviceNameLabel.text = @"";
    [self clearData];
}

- (void)preparePeripheral {
    if ([self.connectedPeripheral state] == CBPeripheralStateConnected) {
        self.isConnected = YES;
        self.connectedPeripheral.delegate = self;
        [self.activityLogHelper logSessionStartIfNeededWithDeviceName:self.connectedPeripheral.name ?: @"Unknown"];
        if ([self.connectedPeripheral services].count > 0) {
            [self discoverPeripheralCharacteristicsForServices];
        } else {
            [self.activityLogHelper logDiscoverServicesRequest];
            [self.connectedPeripheral discoverServices:self.centralManager.serviceUUIDs];
        }
    } else if ([self.connectedPeripheral state] == CBPeripheralStateDisconnected) {
        [self disconnectPeripheral];
        [self resetConnectedPeripheralData];
        [self presentDeviceSelectionViewController:YES];
    } else {
        NSLog(@"The app has entered an unhandled state, bailing back to the menu.");
        [self.navigationController popViewControllerAnimated:YES];
    }
}

- (void)discoverPeripheralCharacteristicsForServices {
    [self.activityLogHelper logDiscoverCharacteristicsRequestWithServices:self.connectedPeripheral.services];
    for (CBService *service in self.connectedPeripheral.services) {
        [self.connectedPeripheral discoverCharacteristics:@[
                                                            [CBUUID UUIDWithString:SILCharacteristicNumberTemperatureMeasurement],
                                                            [CBUUID UUIDWithString:SILCharacteristicNumberTemperatureMeasurementType],
                                                            ]
                                               forService:service];
    }
}

#pragma mark - Central Manager status 

- (void) showAlert: (NSString *) stateString {
    UIAlertAction* okButton = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault
                                handler:^(UIAlertAction * action) {
                                    [self.navigationController popViewControllerAnimated:YES];
                                }];

    UIAlertController * alert = [UIAlertController alertControllerWithTitle:@"Bluetooth Disabled" message:stateString preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:okButton];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (central.state == CBManagerStatePoweredOff) {
        [self tearDownWithEndReason:@"bluetooth_disabled" disconnect:NO];
        [self showAlert:@"You will be redirected to the home screen. Turn on Bluetoooth to use Health Thermometer"];
    }
}

#pragma mark - Central Manager Notifications

- (void)registerForBluetoothControllerNotifications {
    [self unregisterForBluetoothControllerNotifications];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleCentralManagerDidDisconnectPeripheralNotification:)
                                                 name:SILCentralManagerDidDisconnectPeripheralNotification
                                               object:self.centralManager];
}

- (void)unregisterForBluetoothControllerNotifications {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:SILCentralManagerDidDisconnectPeripheralNotification
                                                  object:self.centralManager];
}

- (void)handleCentralManagerDidDisconnectPeripheralNotification:(NSNotification *)notification {
    [self.activityLogHelper logDisconnected];
    [self tearDownWithEndReason:@"device_disconnected" disconnect:NO];
    [self resetConnectedPeripheralData];
    [self postNotIntentionallyBackFromThermometerNotification];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)postNotIntentionallyBackFromThermometerNotification {
    [[NSNotificationCenter defaultCenter] postNotificationName:@"NotIntentionallyBackFromThermometer" object:self userInfo:nil];
}

#pragma mark - CBPeripheralDelegate

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverServices:(NSError *)error {
    [self.activityLogHelper peripheral:peripheral didDiscoverServices:error];
    if (error) {
        NSLog(@"didDiscoverServices error: %@", error);
    } else {
        NSLog(@"didDiscoverService: %@", [peripheral services]);
        [self discoverPeripheralCharacteristicsForServices];
    }
}

// DidDiscoverCharacteristicsForService call
- (void)peripheral:(CBPeripheral *)peripheral didDiscoverCharacteristicsForService:(CBService *)service error:(NSError *)error {

    [self.activityLogHelper peripheral:peripheral didDiscoverCharacteristicsForService:service error:error];

    if (error) {
        NSLog(@"didDiscoverCharacteristicsForService: %@ error: %@", service, error);
    } else {
        NSLog(@"didDiscoverCharacteristicsForService: %@ characteristics: %@", [peripheral services], service.characteristics);
        for (CBCharacteristic *characteristic in service.characteristics) {
            if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberTemperatureMeasurement]]) {
                self.temperatureMeasurementCharacteristic = characteristic;
                [peripheral setNotifyValue:YES forCharacteristic:characteristic];
            } else if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberTemperatureMeasurementType]]) {
                [self.activityLogHelper logReadRequestForCharacteristic:characteristic];
                [peripheral readValueForCharacteristic:characteristic];
            }
        }
    }
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateNotificationStateForCharacteristic:(CBCharacteristic *)characteristic error:(NSError *)error {
    [self.activityLogHelper peripheral:peripheral didUpdateNotificationStateForCharacteristic:characteristic error:error];
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateValueForCharacteristic:(CBCharacteristic *)characteristic error:(NSError *)error {
    [self.activityLogHelper peripheral:peripheral didUpdateValueForCharacteristic:characteristic error:error];
    if (error) {
        NSLog(@"didUpdateValueForCharacteristic: %@ error: %@", characteristic, error);
    } else {
        NSLog(@"didUpdateValueForCharacteristic: %@ data: %@", characteristic, [characteristic value]);
        if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberTemperatureMeasurement]]) {
            self.recentTemperatureMeasurement = [SILTemperatureMeasurement decodeTemperatureMeasurementWithData:[characteristic value]];
        } else if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:SILCharacteristicNumberTemperatureMeasurementType]]) {
            self.recentTemperatureMeasurementType = [SILTemperatureMeasurement decodeTemperatureMeasurementWithTemptype:[characteristic value]];
        }
    }
}

#pragma mark - UICollectionViewDataSource

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.temperatureMeasurements.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    SILBarGraphCollectionViewCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:NSStringFromClass([SILBarGraphCollectionViewCell class])
                                                                           forIndexPath:indexPath];
    SILTemperatureMeasurement *temperatureMeasurement = self.temperatureMeasurements[indexPath.row];

    NSRange temperatureRange;
    if (self.displayInFahrenheit) {
        temperatureRange = NSMakeRange(32, 90);
    } else {
        temperatureRange = NSMakeRange(0, 50);
    }
    
    cell.SILBarGraphCollectionViewCellMaxBarRatio = [self calculateRatio];
    [cell configureWithTemperatureMeasurement:temperatureMeasurement
                                  isFahrenheit:self.displayInFahrenheit
                                         range:temperatureRange];
    cell.alpha = 1.0 - (0.05 * indexPath.row);

    return cell;
}

- (CGFloat)calculateRatio {
    return self.measurementCollectionView.frame.size.height / self.view.frame.size.height;
}

#pragma mark - UICollectionViewDelegateFlowLayout

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        return CGSizeMake(146, collectionView.bounds.size.height);
    } else {
        CGFloat screenWidth = [[[UIApplication sharedApplication] delegate] window].frame.size.width;
        return CGSizeMake((screenWidth - 10) / 5.0, collectionView.bounds.size.height);
    }
}

#pragma mark - SILDeviceSelectionViewControllerDelegate

- (void)deviceSelectionViewController:(SILDeviceSelectionViewController *)viewController didSelect:(SILDiscoveredPeripheral *)peripheral {
    [self.devicePopoverController dismissPopoverAnimated:YES completion:^{
        self.devicePopoverController = nil;

        self.connectedPeripheral = peripheral.peripheral;
        self.deviceNameLabel.text = self.connectedPeripheral.name;
        [self.activityLogHelper logSessionStartIfNeededWithDeviceName:self.connectedPeripheral.name ?: @"Unknown"];
        [self registerForBluetoothControllerNotifications];
        [self preparePeripheral];
    }];
}

- (void)didDismissDeviceSelectionViewController {
    [self.devicePopoverController dismissPopoverAnimated:YES completion:nil];
}

#pragma mark - WYPopoverControllerDelegate

- (void)popoverControllerDidDismissPopover:(WYPopoverController *)popoverController {
    [self.devicePopoverController dismissPopoverAnimated:YES completion:nil];
    self.devicePopoverController = nil;

    [self tearDownWithEndReason:@"user_exit" disconnect:NO];
    [self.navigationController popViewControllerAnimated:YES];
}

- (IBAction)backButtonWasTapped:(id)sender {
    [self exitDemoFromUserBackAction];
}

@end
