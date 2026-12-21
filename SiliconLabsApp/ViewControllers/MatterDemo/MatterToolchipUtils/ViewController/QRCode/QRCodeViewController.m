

// module header
#import "QRCodeViewController.h"

// local imports
#import "CHIPUIViewUtils.h"
#import "DefaultsUtils.h"
#import "DeviceSelector.h"
#import "UIButton+SILMatterStyle.h"
#import "UIColor+SILColors.h"
#import "BlueGecko-Swift.h"
#import <Matter/MTRDeviceAttestationDelegate.h>
#import <Matter/MTRSetupPayload.h>
#import <Matter/Matter.h>
#import <SVProgressHUD/SVProgressHUD.h>

#define INDICATOR_DELAY 0.5 * NSEC_PER_SEC
#define ERROR_DISPLAY_TIME 2.0 * NSEC_PER_SEC
#define kOFFSET_FOR_KEYBOARD 180.0

// The expected Vendor ID for CHIP demos
// 0xFFF1: Chip's Vendor Id
#define EXAMPLE_VENDOR_ID 0xFFF1

#define EXAMPLE_VENDOR_TAG_IP 1
#define MAX_IP_LEN 46

#define NETWORK_CHIP_PREFIX @"CHIP-"

@interface QRCodeViewController ()

@property (nonatomic, strong) AVCaptureSession * captureSession;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer * videoPreviewLayer;

@property (strong, nonatomic) NSDictionary * ledgerRespond;

@property (strong, nonatomic) UIActivityIndicatorView * activityIndicator;
@property (strong, nonatomic) UILabel * errorLabel;

@property (readwrite) MTRDeviceController * chipController;
@property (nonatomic, strong) MTRBaseClusterNetworkCommissioning * cluster;

@property (strong, nonatomic) NFCNDEFReaderSession * session;
@property (strong, nonatomic) MTRSetupPayload * setupPayload;
@property (strong, nonatomic) DeviceSelector * deviceList;
@property (strong, nonatomic) NSData * datasetValue;
@property (strong, nonatomic) NSMutableArray * deviceListVal;

@property (strong, nonatomic) MTRDescriptorClusterDeviceTypeStruct * descriptorClusterDeviceTypeStruct;
@property (strong, nonatomic) NSMutableArray * deviceListTemp;
@property (strong, nonatomic) UITextField * passTextField;
@property (nonatomic, assign) BOOL didLogQRDetectionThisSession;
@property (nonatomic, assign) BOOL isProcessingScannedQR;
@property (nonatomic, copy) NSString *commissioningPhase;
@property (nonatomic, strong, nullable) NSError *lastCommissioningError;
@property (nonatomic, assign) BOOL networkCredentialsWereSent;
@property (nonatomic, assign) BOOL attestationDidFail;

@end

@interface CHIPToolDeviceAttestationDelegate : NSObject <MTRDeviceAttestationDelegate>

@property (weak, nonatomic) QRCodeViewController * viewController;
- (instancetype)initWithViewController:(QRCodeViewController *)viewController;
@end

@implementation QRCodeViewController {
    dispatch_queue_t _captureSessionQueue;
    uint64_t currentDeviceId;
    int currentIntDeviceId;
}

NSString * isThread;
NSMutableArray * MKdeviceListTemp;
UIButton * eyeButton;
UIAlertController * alertControllerWifi;
BOOL passIsShow;
NSString *ssidStr;
NSString *passwordStr;
NSNumber * nodeIdAfterCommision;
NSNumber * deviceTypeAfterCommission;
NSString * savedStrQrCode;
NSError * savedError;
UIButton * backButton;

// MARK: UI Setup

- (void)setupUI {
    self.navigationItem.title = @"Commissioning Device";
    
    self.qrView.layer.cornerRadius = 8;
    _manualQrCodeTextField.backgroundColor = [UIColor whiteColor];
    _nameInputTextField.backgroundColor = [UIColor whiteColor];
    self.hintLbl.text = @"Please position the camera to point at the QR Code.";
    _qrCodeInfoView.hidden = TRUE;
    _qrCodeInfoBGView.layer.cornerRadius = 5;
    _qrCodeInfoBGView.layer.masksToBounds = YES;

    _qrCodeInfoButton.layer.cornerRadius = 10;
    _qrCodeInfoButton.layer.masksToBounds = YES;

    _cancelButton.layer.cornerRadius = 10;
    _cancelButton.layer.masksToBounds = YES;
    _cancelButton.layer.borderWidth = 1.5;
    _cancelButton.layer.borderColor = [UIColor sil_siliconLabsRedColor].CGColor;
    _cancelButton.backgroundColor = [UIColor whiteColor];
    _addDeviceNameView.hidden = TRUE;
    _addDeviceNamePopupView.layer.cornerRadius = 5;
    _addDeviceButton.layer.cornerRadius = SILMatterButtonCornerRadius - 5.0;
    _commissioningDeviceProgressView.hidden = TRUE;
    backButton.enabled = YES;
    _commissioningPopupView.layer.cornerRadius = 10;
    UIBezierPath *shadowPath = [UIBezierPath bezierPathWithRect:_commissioningPopupView.bounds];
    _commissioningPopupView.layer.masksToBounds = NO;
    _commissioningPopupView.layer.shadowColor = [UIColor blackColor].CGColor;
    _commissioningPopupView.layer.shadowOffset = CGSizeMake(1.0f, 1.0f);
    _commissioningPopupView.layer.shadowOpacity = 0.2f;
    _commissioningPopupView.layer.shadowPath = shadowPath.CGPath;
    _loaderIndicator.transform = CGAffineTransformMakeScale(1.5, 1.5);
}

// MARK: UIViewController methods

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_session invalidateSession];
    _session = nil;
    NSDictionary* userInfo = @{@"controller": @"QRCodeViewController"};
    
    [[NSNotificationCenter defaultCenter]
     postNotificationName:@"controllerNotification"
     object:self userInfo:userInfo];
}

- (void)dismissKeyboard {
    [_manualQrCodeTextField resignFirstResponder];
    [_nameInputTextField resignFirstResponder];
    _baseViewTopConstraint.constant = 0;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self setupUI];
    [self.activityLogHelper logCommissioningScreenOpened];
    [self.activityLogHelper resetCommissioningGuideStepTracking];
    [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepDeviceInCommissioningMode
                                                details:@"Triggered by: App\nAction: Administrator opened Matter commissioning\nRequirement: Accessory must be in commissioning mode (Standard or User-Directed)"];
    
    savedStrQrCode = @"";
    savedError = nil;
    dispatch_queue_t callbackQueue = dispatch_queue_create("com.csa.matter.qrcodevc.callback", DISPATCH_QUEUE_SERIAL);
    self.chipController = InitializeMTR();
    [self.chipController setDeviceControllerDelegate:self queue:callbackQueue];
    
    UITapGestureRecognizer * tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    [self.view addGestureRecognizer:tap];
    
    [self manualCodeInitialState];
    [self qrCodeInitialState];
    [[NSUserDefaults standardUserDefaults] setBool:false forKey:@"isLightDevice"];
    
    _deviceListVal = [[NSMutableArray alloc] init];
    _deviceListVal = [[NSUserDefaults standardUserDefaults] valueForKey:@"DEVICE_LIST"];
    
    isThread = @"";
    self.commissioningPhase = @"Commissioning started";
    self.lastCommissioningError = nil;
    self.networkCredentialsWereSent = NO;
    self.attestationDidFail = NO;
    
    [self setLeftAlignedTitle: @"Back"];
}

- (void)updateCommissioningPhase:(NSString *)phase {
    self.commissioningPhase = phase;
}

- (void)recordCommissioningError:(NSError * _Nullable)error {
    if (error != nil) {
        self.lastCommissioningError = error;
    }
}

- (SILMatterCommissioningTransport)currentCommissioningTransport {
    if (isThread == nil || [isThread length] == 0) {
        return SILMatterCommissioningTransportUnknown;
    }
    return [isThread isEqualToString:@"THREAD"] ? SILMatterCommissioningTransportThread : SILMatterCommissioningTransportWifi;
}

- (void)logCommissioningStatusUpdate:(int)status {
    NSString *vendorId = _setupPayload.vendorID ? [NSString stringWithFormat:@"%@", _setupPayload.vendorID] : @"";
    NSString *productId = _setupPayload.productID ? [NSString stringWithFormat:@"%@", _setupPayload.productID] : @"";
    NSString *discriminator = _setupPayload.discriminator ? [NSString stringWithFormat:@"%@", _setupPayload.discriminator] : @"";
    NSString *errorDomain = self.lastCommissioningError.domain ?: @"";
    NSString *errorDescription = self.lastCommissioningError.localizedDescription ?: @"";
    int errorCode = self.lastCommissioningError ? (int)self.lastCommissioningError.code : 0;
    int datasetBytes = self.datasetValue ? (int)self.datasetValue.length : 0;

    [self.activityLogHelper logCommissioningStatusUpdateWithStatus:status
                                                             phase:self.commissioningPhase ?: @"Unknown"
                                                         transport:[self currentCommissioningTransport]
                                                          deviceId:currentIntDeviceId > 0 ? currentIntDeviceId : currentDeviceId
                                                          vendorId:vendorId
                                                         productId:productId
                                                     discriminator:discriminator
                                                              ssid:ssidStr ?: @""
                                                threadDatasetBytes:datasetBytes
                                            networkCredentialsSent:self.networkCredentialsWereSent
                                                 attestationFailed:self.attestationDidFail
                                                   lastErrorDomain:errorDomain
                                                     lastErrorCode:errorCode
                                              lastErrorDescription:errorDescription];
}

- (void) setLeftAlignedTitle:(NSString*) text {
    backButton = [[UIButton alloc] initWithFrame: CGRectMake(0, 0, 80.0f, 44.0f)];
    UIImage *backImage = [UIImage imageNamed:@"btn_navbar_back"];
    [backButton setImage:backImage  forState:UIControlStateNormal];
    // Shift 10pt right so the back control is not flush against the screen edge.
    backButton.contentEdgeInsets = UIEdgeInsetsMake(0, -10, 0, 0);
    backButton.titleEdgeInsets = UIEdgeInsetsMake(0, 10, 0, -10);
    [backButton setTitle:text forState:UIControlStateNormal];
    [backButton addTarget:self action: @selector(goback) forControlEvents:UIControlEventTouchUpInside];
    UIBarButtonItem *backButtonItem = [[UIBarButtonItem alloc] initWithCustomView: backButton];
    self.navigationItem.leftBarButtonItems = [NSArray arrayWithObjects: backButtonItem, nil];
}

- (void)goback {
    [self.navigationController popViewControllerAnimated: YES];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear: animated];
    [CHIPUIViewUtils addRedLineBelowNavigationBarTo:self];
    _manualQrCodeTextField.delegate = self;
    _nameInputTextField.delegate = self;
    _manualQrCodeTextField.tintColor = UIColor.blackColor;
    //_manualQrCodeTextField.text =@"MT:6FCJ142C00KA0648G00";
    // Open Camera View
    [self openCameraView];
    passIsShow = FALSE;
    backButton.enabled = YES;
    _commissionCancelButton.enabled = NO;
    [_commissionCancelButton setTitleColor:UIColor.grayColor forState: normal];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    // unregister for keyboard notifications while not visible.
    //    [[NSNotificationCenter defaultCenter] removeObserver:self name:UIKeyboardWillShowNotification object:nil];
    //    [[NSNotificationCenter defaultCenter] removeObserver:self name:UIKeyboardWillHideNotification object:nil];
}

- (void)saveDevice:(NSNumber *)nodeId {
    uint64_t devId = nodeId.intValue;
    [self.activityLogHelper logDescriptorReadStartedWithNodeId:devId];
    
    if (MTRGetConnectedDeviceWithID(devId, ^(MTRBaseDevice * _Nullable chipDevice, NSError * _Nullable error) {
        if (chipDevice) {
            MTRBaseClusterDescriptor * descriptorCluster =
            [[MTRBaseClusterDescriptor alloc] initWithDevice:chipDevice
                                                    endpoint:1
                                                       queue:dispatch_get_main_queue()];
            //readAttributeDeviceTypeListWithCompletion
            [descriptorCluster readAttributeDeviceTypeListWithCompletion:^(NSArray * _Nullable value, NSError * _Nullable error) {
                
            //[descriptorCluster readAttributeDeviceListWithCompletionHandler:^( NSArray * _Nullable value, NSError * _Nullable error) {
                if (error) {
                    [self.activityLogHelper logDescriptorReadFailedWithReason:error.localizedDescription ?: @"Descriptor read failed"];
                    _commissioningDeviceProgressView.hidden = TRUE;
                    backButton.enabled = YES;
                    [self refresh];
                    return;
                }
                self->_descriptorClusterDeviceTypeStruct = value[0];
                nodeIdAfterCommision = nodeId;
                deviceTypeAfterCommission = self->_descriptorClusterDeviceTypeStruct.deviceType;
                NSString *deviceTypeString = [NSString stringWithFormat:@"%@", self->_descriptorClusterDeviceTypeStruct.deviceType];
                [self.activityLogHelper logDeviceTypeDiscoveredWithDeviceType:deviceTypeString
                                                              deviceTypeName:[SILMatterActivityLogHelper deviceTypeNameFor:deviceTypeString]];
                [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepCaseSessionCommissioningComplete
                                                          details:[NSString stringWithFormat:@"Node ID: %@\nDevice Type: %@ (%@)\nAction: CASE commissioning completed and descriptor cluster read succeeded.",
                                                                   nodeId, deviceTypeString, [SILMatterActivityLogHelper deviceTypeNameFor:deviceTypeString]]];
                
                dispatch_async(dispatch_get_main_queue(), ^{
                    _commissioningDeviceProgressView.hidden = TRUE;
                    backButton.enabled = YES;
                    [self->_delegate affterCommission:nodeId];
                    // Add device name
                    NSLog(@"Cluster DeviceType :- %@",self->_descriptorClusterDeviceTypeStruct.deviceType);

                    self->_nameInputTextField.text = [CHIPUIViewUtils addDeviceTitle:[NSString stringWithFormat:@"%@",self->_descriptorClusterDeviceTypeStruct.deviceType]]; // 269 = thread // 257 = wifi (old)
                    self->_addDeviceNameView.hidden = FALSE;
                });
            }];
        } else {
            NSLog(@"Failed to establish a connection with the device");
            NSLog(@"deviceListTemp:- %@",MKdeviceListTemp);
            [self.activityLogHelper logDeviceConnectionFailedWithReason:@"Failed to establish a connection with the device"];
            dispatch_async(dispatch_get_main_queue(), ^{
                // [SVProgressHUD dismiss];
                _commissioningDeviceProgressView.hidden = TRUE;
                backButton.enabled = YES;
            });
        }
    })) {
        NSLog(@"Waiting for connection with the device");
    } else {
        NSLog(@"Failed to trigger the connection with the device");
        [self.activityLogHelper logDeviceConnectionFailedWithReason:@"Failed to trigger the connection with the device"];
        dispatch_async(dispatch_get_main_queue(), ^{
            // [SVProgressHUD dismiss];
            _commissioningDeviceProgressView.hidden = TRUE;
            backButton.enabled = YES;
        });
    }
}
- (void) openCameraView {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, INDICATOR_DELAY), dispatch_get_main_queue(), ^{
        [self scanningStartState];
        [self startScanning];
    });
}

- (void)setVendorIDOnAccessory {
    NSLog(@"Call to setVendorIDOnAccessory");
    if (MTRGetConnectedDevice(^(MTRBaseDevice * _Nullable device, NSError * _Nullable error) {
        if (!device) {
            NSLog(@"Status: Failed to establish a connection with the device");
        }
    })) {
        NSLog(@"Status: Waiting for connection with the device");
    } else {
        NSLog(@"Status: Failed to trigger the connection with the device");
    }
}

// MARK: MTRDeviceControllerDelegate
- (void)controller:(MTRDeviceController *)controller commissioningSessionEstablishmentDone:(NSError * _Nullable)error {
    if (error != nil) {
        NSLog(@"Got pairing error back %@", error);
        [self updateCommissioningPhase:@"BLE pairing"];
        [self recordCommissioningError:error];
        [self.activityLogHelper logCommissioningGuideStepFailed:SILMatterCommissioningGuideStepPaseSessionEstablished
                                                         reason:error.localizedDescription ?: @"PASE / commissioning session establishment failed"];
        [self.activityLogHelper logCommissioningSessionFailedWithReason:error.localizedDescription ?: @"Unknown pairing error"];
        dispatch_async(dispatch_get_main_queue(), ^{
            // [SVProgressHUD dismiss];
            _commissioningDeviceProgressView.hidden = TRUE;
            backButton.enabled = YES;
        });
    } else {
        MTRDeviceController * controller = InitializeMTR();
        uint64_t deviceId = MTRGetLastPairedDeviceId();
        MTRBaseDevice * device = [controller deviceBeingCommissionedWithNodeID:@(deviceId) error:NULL];
        if (device.sessionTransportType == MTRTransportTypeBLE) {
            [self updateCommissioningPhase:@"BLE session established"];
            [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepPaseSessionEstablished
                                                      details:[NSString stringWithFormat:@"Session transport: BLE\nDevice ID: %llu\nPASE commissioning channel is ready for attestation and network provisioning.", deviceId]];
            [self.activityLogHelper logCommissioningSessionEstablishedWithSessionTransport:@"BLE"];
            dispatch_async(dispatch_get_main_queue(), ^{
                //CHANGE...
                //ALERT...
                if([isThread isEqualToString:@"THREAD"]){
                    //Commented for flow change...
                    //[self retrieveAndSendThreadCredentials];
                    
                    [self commissionWithThread:self.datasetValue];
                }else if ([isThread isEqualToString:@"WIFI"]){
                    //Commented for flow change...
                    //[self retrieveAndSendWiFiCredentials];
                    [self commissionWithSSID:ssidStr password:passwordStr];
//                  [self commissionWithSSID:@"MantoshiPhone8" password:@"loveumom"];
                }
                [self->_deviceList refreshDeviceList];
            });
        } else {
//            MTRCommissioningParameters * params = [[MTRCommissioningParameters alloc] init];
//            params.deviceAttestationDelegate = [[CHIPToolDeviceAttestationDelegate alloc] initWithViewController:self];
//            params.failSafeExpiryTimeoutSecs = @600;
//            // [SVProgressHUD dismiss];
//            _commissioningDeviceProgressView.hidden = TRUE;
//            backButton.enabled = YES;
//            [self showAlertPopup:kDeviceRetrievingErrorMessage];
//            NSError * error;
//            if (![controller commissionDevice: deviceId commissioningParams: params error: &error]) {
//                NSLog(@"Failed to commission Device %llu, with error %@", deviceId, error);
//            }
            
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_commissioningDeviceProgressView.hidden = TRUE;
                backButton.enabled = YES;
                [self.activityLogHelper logCommissioningSessionFailedWithReason:@"Non-BLE session transport during commissioning"];
                [self showAlertPopup:kDeviceRetrievingErrorMessage];
            });
        }
    }
}

- (NSString *)discoveryCapabilities:(MTRSetupPayload *)payload {
    if (payload.rendezvousInformation == nil) {
        return @"Unknown";
    }
    switch ([payload.rendezvousInformation unsignedLongValue]) {
        case MTRDiscoveryCapabilitiesNone:
            return @"Unknown";
        case MTRDiscoveryCapabilitiesOnNetwork:
        case MTRDiscoveryCapabilitiesBLE:
            return @"BLE";
        case MTRDiscoveryCapabilitiesAllMask:
            return @"Default";
        case MTRDiscoveryCapabilitiesSoftAP:
            return @"Wi-Fi";
        default: return @"Default";
    }
}

- (NSString *)setupPINStringFromPayload:(MTRSetupPayload *)payload {
    if (@available(iOS 16.1, *)) {
        return [NSString stringWithFormat:@"%@", payload.setUpPINCode];
    }
    return @"N/A";
}

- (void)logParsedPayloadWithInputMethod:(NSString *)inputMethod
                              rawPayload:(NSString *)rawPayload
                                 payload:(MTRSetupPayload *)payload
                                   error:(NSError *)error {
    if (error != nil || payload == nil) {
        NSString *reason = error.localizedDescription ?: @"Invalid Matter setup payload";
        [self recordCommissioningError:error];
        [self.activityLogHelper logQRPayloadParseFailedWithInputMethod:inputMethod reason:reason];
        return;
    }

    [self updateCommissioningPhase:@"Setup payload ready"];
    NSString *flowLabel = [SILMatterActivityLogHelper commissioningFlowLabelFor:(int)payload.commissioningFlow];
    [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepScanQRCode
                                              details:[NSString stringWithFormat:
                                                       @"Triggered by: App\nInput method: %@\nCommissioning mode: %@\nRaw payload: %@\nVendor ID: %@\nProduct ID: %@\nDiscriminator: %@\nDiscovery: %@",
                                                       inputMethod, flowLabel, rawPayload ?: @"",
                                                       payload.vendorID, payload.productID, payload.discriminator,
                                                       [self discoveryCapabilities:payload]]];
    [self.activityLogHelper logQRPayloadParsedWithInputMethod:inputMethod
                                                   rawPayload:rawPayload ?: @""
                                                      version:[NSString stringWithFormat:@"%@", payload.version]
                                                     vendorID:[NSString stringWithFormat:@"%@", payload.vendorID]
                                                    productID:[NSString stringWithFormat:@"%@", payload.productID]
                                                discriminator:[NSString stringWithFormat:@"%@", payload.discriminator]
                                                     setupPIN:[self setupPINStringFromPayload:payload]
                                        discoveryCapabilities:[self discoveryCapabilities:payload]
                                            commissioningFlow:[NSString stringWithFormat:@"%lu", (unsigned long)payload.commissioningFlow]];
}

- (void)resetQRDetectionLoggingState {
    self.didLogQRDetectionThisSession = NO;
    self.isProcessingScannedQR = NO;
    self.commissioningPhase = @"Commissioning started";
    self.lastCommissioningError = nil;
    self.networkCredentialsWereSent = NO;
    self.attestationDidFail = NO;
}

// MARK: UI Helper methods

- (void) showQRCodeInfo:(MTRSetupPayload *) payload strQrCode:(NSString *)strQrCode error:(NSError *)error {
    _qrCodeInfoView.hidden = FALSE;
    
    savedStrQrCode = strQrCode;
    savedError = error;
    
    _versionLabel.text = [NSString stringWithFormat: @" Version:  %@", payload.version];
    _vendorIdLabel.text = [NSString stringWithFormat: @" Vendor ID:  %@", payload.vendorID];
    _productIdLabel.text = [NSString stringWithFormat: @" Product ID:  %@", payload.productID];
    _discriminatorLabel.text = [NSString stringWithFormat: @" Discriminator:  %@", payload.discriminator];
    if (@available(iOS 16.1, *)) {
        _setupPinCodeLabel.text = [NSString stringWithFormat: @" Set up PIN Code:  %@", payload.setUpPINCode];
    } else {
        _setupPinCodeLabel.text = @"N/A";
    }
    NSString * discoveryCapabilities = [self discoveryCapabilities: payload];
    _discoveryCapabilitiesLabel.text = [NSString stringWithFormat: @" Discovery Capabilities: %@", discoveryCapabilities];
    _commissioningFlow.text = [NSString stringWithFormat: @" Commissioning Flow:  %lu", payload.commissioningFlow];
}

- (void)manualCodeInitialState {
    _activityIndicator.hidden = YES;
    // [SVProgressHUD dismiss];
    _commissioningDeviceProgressView.hidden = TRUE;
    backButton.enabled = YES;
    _errorLabel.hidden = YES;
}

- (void)qrCodeInitialState {
    if ([_captureSession isRunning]) {
        [_captureSession stopRunning];
    }
    if ([_activityIndicator isAnimating]) {
        [_activityIndicator stopAnimating];
    }
    _activityIndicator.hidden = YES;
    // [SVProgressHUD dismiss];
    _commissioningDeviceProgressView.hidden = TRUE;
    backButton.enabled = YES;
    _captureSession = nil;
}

- (void)scanningStartState {
    _errorLabel.hidden = YES;
}

- (void)manualCodeEnteredStartState {
    // [SVProgressHUD showWithStatus: @"Commissioning Device..."];
    _commissioningDeviceProgressView.hidden = false;
    backButton.enabled = NO;
    _errorLabel.hidden = YES;
    _manualQrCodeTextField.text = @"";
}

- (void)postScanningQRCodeState {
    _captureSession = nil;
    // [SVProgressHUD showWithStatus: @"Commissioning Device..."];
    _commissioningDeviceProgressView.hidden = false;
    backButton.enabled = NO;

}

- (void)showError:(NSError *)error {
    [self->_activityIndicator stopAnimating];
    self->_activityIndicator.hidden = YES;
    //[SVProgressHUD dismiss];
    _commissioningDeviceProgressView.hidden = TRUE;
    backButton.enabled = YES;
    self->_errorLabel.text = error.localizedDescription;
    self->_errorLabel.hidden = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ERROR_DISPLAY_TIME), dispatch_get_main_queue(), ^{
        self->_errorLabel.hidden = YES;
    });
}

- (void)showPayload:(MTRSetupPayload *)payload rawPayload:(NSString *)rawPayload isManualCode:(BOOL)isManualCode {
    self->_errorLabel.hidden = YES;
    // reset the view and remove any preferences that were stored from a previous scan
    //    self->_setupPayloadView.hidden = NO;
    
    //    [self updateUIFields: payload rawPayload: rawPayload isManualCode: isManualCode];
    [self parseOptionalData: payload];
    [self handleRendezVous: payload rawPayload: rawPayload];
}

// Retrieve And Send WiFi Credentials
- (void)retrieveAndSendWiFiCredentials:(NSString *)strQrCode error:(NSError *)error {
    NSLog(@"commissionWithSSID = 2");
    alertControllerWifi = [UIAlertController alertControllerWithTitle:@"WiFi Configuration"
                                                              message:@"Input network SSID and password that your phone is connected to."
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [alertControllerWifi addTextFieldWithConfigurationHandler:^(UITextField * textField) {
        textField.placeholder = @"Network SSID";
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.borderStyle = UITextBorderStyleRoundedRect;
        
        NSString * networkSSID = MTRGetDomainValueForKey(MTRToolDefaultsDomain, kNetworkSSIDDefaultsKey);
        if ([networkSSID length] > 0) {
            textField.text = networkSSID;
        }
    }];
    [alertControllerWifi addTextFieldWithConfigurationHandler:^(UITextField * textField) {
        
        eyeButton = [UIButton buttonWithType: UIButtonTypeCustom];
        eyeButton.clipsToBounds = TRUE;
        eyeButton.imageEdgeInsets = UIEdgeInsetsMake(0, 0, 0, 5);
        eyeButton.frame = CGRectMake(0, 0, 44, 44);
        [eyeButton setTintColor:UIColor.blackColor];
        [eyeButton setImage:[UIImage imageNamed:@"eye_hide.png"] forState:UIControlStateNormal];
        [eyeButton addTarget:self action:@selector(eyeButtonReleased:) forControlEvents:UIControlEventTouchUpInside];
        
        [textField setSecureTextEntry:YES];
        textField.placeholder = @"Password";
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.borderStyle = UITextBorderStyleRoundedRect;
        textField.secureTextEntry = YES;
        
        textField.rightView = eyeButton;
        textField.rightViewMode = UITextFieldViewModeWhileEditing;
        
        NSString * networkPassword = MTRGetDomainValueForKey(MTRToolDefaultsDomain, kNetworkPasswordDefaultsKey);
        if ([networkPassword length] > 0) {
            textField.text = networkPassword;
        }
    }];
    [alertControllerWifi addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                                            style:UIAlertActionStyleDefault
                                                          handler:^(UIAlertAction * action) {
        [self.activityLogHelper logWiFiCredentialsCancelled];
        [self refresh];
    }]];
    
    __weak typeof(self) weakSelf = self;
    [alertControllerWifi
     addAction:[UIAlertAction actionWithTitle:@"Send"
                                        style:UIAlertActionStyleDefault
                                      handler:^(UIAlertAction * action) {
        typeof(self) strongSelf = weakSelf;
        if (strongSelf) {
            NSArray * textfields = alertControllerWifi.textFields;
            UITextField * networkSSID = textfields[0];
            UITextField * networkPassword = textfields[1];
            if ([networkSSID.text length] > 0) {
                MTRSetDomainValueForKey(MTRToolDefaultsDomain, kNetworkSSIDDefaultsKey, networkSSID.text);
            }
            
            if ([networkPassword.text length] > 0) {
                MTRSetDomainValueForKey(MTRToolDefaultsDomain, kNetworkPasswordDefaultsKey, networkPassword.text);
            }
            //CHANGE...
            NSLog(@"New SSID: %@ Password: %@", networkSSID.text, networkPassword.text);
            
            //Commented for flow change...
            
            //[strongSelf commissionWithSSID:networkSSID.text password:networkPassword.text];

            //Add for flow change...
            ssidStr = networkSSID.text;
            passwordStr = networkPassword.text;
            [self updateCommissioningPhase:@"Network credentials collected"];
            [self.activityLogHelper logWiFiCredentialsSubmittedWithSsid:ssidStr
                                                       passwordProvided:([passwordStr length] > 0)];
//            [self postScanningQRCodeState];
            
            NSLog(@" ssidStr = %@", ssidStr);
            NSLog(@" passwordStr = %@", passwordStr);
            
            // call method whatever u need
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, INDICATOR_DELAY), dispatch_get_main_queue(), ^{
                NSLog(@"_setupPayload %@", _setupPayload);
                NSLog(@"strQrCode %@", strQrCode);
                NSLog(@"strQrCode %@", error);
                
                [self displayQRCodeInSetupPayloadView:self->_setupPayload rawPayload:strQrCode error:error];
            });
        }
    }]];
    [self presentViewController:alertControllerWifi animated:YES completion:nil];
}

// Password show and hide action
- (void)eyeButtonReleased:(id)sender {
    UITextField * networkPassword = alertControllerWifi.textFields[1];
    if (passIsShow){
        networkPassword.secureTextEntry = YES;
        [eyeButton setImage:[UIImage imageNamed:@"eye_hide.png"] forState:UIControlStateNormal];
        passIsShow = FALSE;
    } else {
        networkPassword.secureTextEntry = NO;
        [eyeButton setImage:[UIImage imageNamed:@"eye_view.png"] forState:UIControlStateNormal];
        passIsShow = TRUE;
    }
}

// Retrieve And Send Thread Credentials
- (void)retrieveAndSendThreadCredentials:(NSString *)strQrCode error:(NSError *)error  {
    UITextView *inputTextView = [[UITextView alloc] initWithFrame:CGRectZero];
    
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"Thread Configuration"
                                                                             message:@"Enter OTBR dataset to connect. \n\n\n\n\n"
                                                                      preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction* send = [UIAlertAction actionWithTitle:@"Send" style:UIAlertActionStyleDefault
                                                 handler:^(UIAlertAction * action) {
        
        NSString *payloadStr = [inputTextView text];
        
        NSLog(@" payload Str :- %@", payloadStr);
        self.datasetValue = [self dataFromHexString: payloadStr];
        if (self.datasetValue == nil || [self.datasetValue length] == 0) {
            [self.activityLogHelper logQRPayloadParseFailedWithInputMethod:@"Thread Dataset" reason:@"Invalid Thread operational dataset hex string"];
        } else {
            [self updateCommissioningPhase:@"Network credentials collected"];
            [self.activityLogHelper logThreadDatasetSubmittedWithByteCount:(int)self.datasetValue.length
                                                                hexPreview:[SILMatterActivityLogHelper hexPreviewFrom:self.datasetValue maxLength:32]];
        }
        //self.datasetValue = [self dataFromHexString:@"0e08000000000001000000030000134a0300001735060004001fffe0020822062d5f404109330708fdefddf810341ca80510274ccd7191c001f337f529bf9e07c960030f4f70656e5468726561642d33356136010235a6041084289c9775df20c8ec1c0ec08426f3980c0402a0f7f8"];
        
        //Commented for flow change...
        
        //Commission With Thread using dataset
        //[self commissionWithThread:self.datasetValue];
        
        //Add for flow change...
        [self postScanningQRCodeState];
        // call method whatever u need
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, INDICATOR_DELAY), dispatch_get_main_queue(), ^{
            [self displayQRCodeInSetupPayloadView:self->_setupPayload rawPayload:strQrCode error:error];
        });
        
    }];
    UIAlertAction* cancel = [UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleDefault
                                                   handler:^(UIAlertAction * action) {
        [self.activityLogHelper logThreadDatasetCancelled];
        [alertController dismissViewControllerAnimated:YES completion:nil];
        [self refresh];
    }];
    [alertController addAction:cancel];
    [alertController addAction:send];
    
    alertController.view.autoresizesSubviews = YES;
    inputTextView.translatesAutoresizingMaskIntoConstraints = NO;
    inputTextView.editable = YES;
    inputTextView.dataDetectorTypes = UIDataDetectorTypeAll;
    inputTextView.text = @"";
    inputTextView.userInteractionEnabled = YES;
    inputTextView.backgroundColor = [UIColor whiteColor];
    inputTextView.scrollEnabled = YES;
    inputTextView.layer.borderWidth = 1.0f;
    inputTextView.layer.borderColor = [[UIColor lightGrayColor] CGColor];
    inputTextView.layer.cornerRadius = 5;
    
    NSLayoutConstraint *leadConstraint = [NSLayoutConstraint constraintWithItem:alertController.view attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual toItem:inputTextView attribute:NSLayoutAttributeLeading multiplier:1.0 constant:-8.0];
    NSLayoutConstraint *trailConstraint = [NSLayoutConstraint constraintWithItem:alertController.view attribute:NSLayoutAttributeTrailing relatedBy:NSLayoutRelationEqual toItem:inputTextView attribute:NSLayoutAttributeTrailing multiplier:1.0 constant:8.0];
    
    NSLayoutConstraint *topConstraint = [NSLayoutConstraint constraintWithItem:alertController.view attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:inputTextView attribute:NSLayoutAttributeTop multiplier:1.0 constant:-85.0];
    // Lift text view 10pt more above Cancel/Send to clear the overlap.
    NSLayoutConstraint *bottomConstraint = [NSLayoutConstraint constraintWithItem:alertController.view attribute:NSLayoutAttributeBottom relatedBy:NSLayoutRelationEqual toItem:inputTextView attribute:NSLayoutAttributeBottom multiplier:1.0 constant:75.0];
    [alertController.view addSubview:inputTextView];
    [NSLayoutConstraint activateConstraints:@[leadConstraint, trailConstraint, topConstraint, bottomConstraint]];
    
    [self presentViewController: alertController animated: YES completion: nil];
}

- (void)commissionWithSSID:(NSString *)ssid password:(NSString *)password {
    
    NSError * error;
    MTRDeviceController * controller = InitializeMTR();
    // create commissioning params in ObjC. Pass those in here with network credentials.
    // maybe this just becomes the new norm
    MTRCommissioningParameters * params = [[MTRCommissioningParameters alloc] init];
    params.wifiSSID = [ssid dataUsingEncoding:NSUTF8StringEncoding];
    params.wifiCredentials = [password dataUsingEncoding:NSUTF8StringEncoding];
    params.deviceAttestationDelegate = [[CHIPToolDeviceAttestationDelegate alloc] initWithViewController:self];
    params.failSafeExpiryTimeoutSecs = @600;
    
    uint64_t deviceId = MTRGetNextAvailableDeviceID() - 1;
    currentIntDeviceId = deviceId;
    NSLog(@"commission int DeviceId - 1 := %d", currentIntDeviceId);
    _commissionCancelButton.enabled = YES;
    [_commissionCancelButton setTitleColor:UIColor.appPrimaryBrand forState: normal];
    [self.activityLogHelper logNetworkCredentialsSentWithTransport:SILMatterCommissioningTransportWifi
                                                                ssid:ssid
                                                   datasetByteCount:0];
    self.networkCredentialsWereSent = YES;
    [self updateCommissioningPhase:@"Network credentials sent"];
    [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepOperationalCertificateAndACL
                                              details:[NSString stringWithFormat:@"Device ID: %llu\nAction: Matter operational commissioning started (operational certificate, ACL, and network provisioning).", deviceId]];
    [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepOperationalNetworkConfiguration
                                              details:[NSString stringWithFormat:@"Transport: Wi-Fi\nSSID: %@\nAction: Operational Wi-Fi credentials sent to the accessory.", ssid]];
    if (![controller commissionDevice:deviceId commissioningParams:params error:&error]) {
        NSLog(@"Failed to commission Device %llu, with error %@", deviceId, error);
        [self recordCommissioningError:error];
        [self.activityLogHelper logNetworkCommissionFailedWithDeviceId:deviceId reason:error.localizedDescription ?: @"Unknown error"];
    }
}

// Commission With Thread
- (void)commissionWithThread:(NSData *)dataSet {
    
    dispatch_async(dispatch_get_main_queue(), ^{
        _commissioningDeviceProgressView.hidden = false;
        backButton.enabled = NO;
    });
    
    NSError * error;
    MTRDeviceController * controller = InitializeMTR();
    // create commissioning params in ObjC. Pass those in here with network credentials.
    // maybe this just becomes the new norm
    MTRCommissioningParameters * params = [[MTRCommissioningParameters alloc] init];
    params.threadOperationalDataset = dataSet;
    params.deviceAttestationDelegate = [[CHIPToolDeviceAttestationDelegate alloc] initWithViewController:self];
    params.failSafeExpiryTimeoutSecs = @6000;
    
    uint64_t deviceId = MTRGetNextAvailableDeviceID() - 1;
    currentIntDeviceId = deviceId;
    _commissionCancelButton.enabled = YES;
    [_commissionCancelButton setTitleColor:UIColor.appPrimaryBrand forState: normal];
    [self.activityLogHelper logNetworkCredentialsSentWithTransport:SILMatterCommissioningTransportThread
                                                                ssid:nil
                                                   datasetByteCount:(int)dataSet.length];
    self.networkCredentialsWereSent = YES;
    [self updateCommissioningPhase:@"Network credentials sent"];
    [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepOperationalCertificateAndACL
                                              details:[NSString stringWithFormat:@"Device ID: %llu\nAction: Matter operational commissioning started (operational certificate, ACL, and network provisioning).", deviceId]];
    [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepOperationalNetworkConfiguration
                                              details:[NSString stringWithFormat:@"Transport: Thread\nDataset length: %lu bytes\nAction: Thread operational dataset sent to the accessory.", (unsigned long)dataSet.length]];

    if (![controller commissionDevice:deviceId commissioningParams:params error:&error]) {
        NSLog(@"Failed to commission Device %llu, with error %@", deviceId, error);
        [self recordCommissioningError:error];
        [self.activityLogHelper logNetworkCommissionFailedWithDeviceId:deviceId reason:error.localizedDescription ?: @"Unknown error"];
    }
}

// Cancel Commissioning Process
- (void) cancelCommissioningProcess {
    NSError * error;
    MTRDeviceController * controller = InitializeMTR();
    NSLog(@"commission int DeviceId - 2 := %d", currentIntDeviceId);
    NSNumber *numberDeviceID = [NSNumber numberWithInt:currentIntDeviceId];
    [controller cancelCommissioningForNodeID: numberDeviceID error: &error];
}

// Change data from hex string
- (NSData *)dataFromHexString:(NSString *) string {
    if([string length] % 2 == 1){
        string = [@"0"stringByAppendingString: string];
    }
    
    const char *chars = [string UTF8String];
    int i = 0, len = (int)[string length];
    
    NSMutableData *data = [NSMutableData dataWithCapacity: len / 2];
    char byteChars[3] = {'\0','\0','\0'};
    unsigned long wholeByte;
    
    while (i < len) {
        byteChars[0] = chars[i++];
        byteChars[1] = chars[i++];
        wholeByte = strtoul(byteChars, NULL, 16);
        [data appendBytes:&wholeByte length:1];
    }
    return data;
}
- (void)refresh {
    [self.activityLogHelper resetCommissioningGuideStepTracking];
    [self resetQRDetectionLoggingState];
    [self.activityLogHelper logQRScannerRestarted];
    dispatch_async(dispatch_get_main_queue(), ^{
        // [SVProgressHUD dismiss];
        self->_commissioningDeviceProgressView.hidden = TRUE;
        backButton.enabled = YES;
        [self openCameraView];
    });
}

-(void) showAlertPopup:(NSString *) message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Alert" message: message preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction *ok = [UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil];
    [alert addAction:ok];
    [self presentViewController:alert animated:YES completion:nil];
}

// MARK: MTRDeviceControllerDelegate
- (void)controller:(MTRDeviceController *)controller commissioningComplete:(NSError * _Nullable)error nodeID:(NSNumber * _Nullable)nodeID {
    NSLog(@" nodeID ===:- %@", nodeID);
    
    dispatch_async(dispatch_get_main_queue(), ^{
        // [SVProgressHUD dismiss];
        self->_commissioningDeviceProgressView.hidden = TRUE;
        backButton.enabled = YES;
    });
    if (error != nil) {
        NSLog(@"Error retrieving device information over Mdns: %@", error);
        [self recordCommissioningError:error];
        [self.activityLogHelper logCommissioningGuideStepFailed:SILMatterCommissioningGuideStepDeviceDiscoveredViaSRP
                                                         reason:error.localizedDescription ?: @"Error retrieving device information over mDNS/SRP"];
        [self.activityLogHelper logCommissioningCompleteFailedWithReason:error.localizedDescription ?: @"Error retrieving device information over mDNS"];
        // Show popup
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showAlertPopup:kDeviceRetrievingErrorMessage];
            [self refresh];
        });
        return;
    }
    
    // track this device
    [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepDeviceDiscoveredViaSRP
                                              details:[NSString stringWithFormat:@"Node ID: %@\nAction: Commissioned device discovered on the operational network (mDNS/SRP).", nodeID]];
    [self.activityLogHelper logCommissioningCompleteWithNodeId:[nodeID unsignedLongLongValue]];
    MTRSetDevicePaired([nodeID unsignedLongLongValue], YES);
    [self setVendorIDOnAccessory];
    
    
    //saved_list
    MKdeviceListTemp = [[NSMutableArray alloc] init];
    //MKdeviceListTemp = [[[NSUserDefaults standardUserDefaults] valueForKey:@"saved_list"] mutableCopy];
    MKdeviceListTemp = [NSMutableArray arrayWithArray:[[NSUserDefaults standardUserDefaults] objectForKey:@"saved_list"]];
    NSLog(@" MKdeviceListTemp == %@\n", MKdeviceListTemp);
    [self saveDevice:nodeID];
    
}

- (void)controller:(MTRDeviceController *)controller commissioneeHasReceivedNetworkCredentials:(NSNumber *)nodeID {
    [self updateCommissioningPhase:@"Network credentials acknowledged"];
}

// MARK: MTRDeviceControllerDelegate
- (void)controller:(MTRDeviceController *)controller readCommissioningInfo:(MTRProductIdentity *)info {
    NSLog(@"readCommissioningInfo, vendorID:%@, productID:%@", info.vendorID, info.productID);
    [self.activityLogHelper logProductIdentityReadWithVendorID:[NSString stringWithFormat:@"%@", info.vendorID]
                                                       productID:[NSString stringWithFormat:@"%@", info.productID]];
    [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepDeviceAttestationAndCompliance
                                              details:[NSString stringWithFormat:@"Vendor ID: %@\nProduct ID: %@\nAction: Commissionee product identity read before attestation/compliance validation.", info.vendorID, info.productID]];
    if (info.vendorID == 0 && info.productID == 0) {
        [self.activityLogHelper logCommissioningGuideStepFailed:SILMatterCommissioningGuideStepDeviceAttestationAndCompliance
                                                         reason:@"Vendor ID and Product ID are zero"];
        [self.activityLogHelper logProductIdentityFailed];
        dispatch_async(dispatch_get_main_queue(), ^{
            // [SVProgressHUD dismiss];
            self->_commissioningDeviceProgressView.hidden = TRUE;
            backButton.enabled = YES;
            [self showAlertPopup:kDeviceRetrievingErrorMessage];
            //[self.navigationController popViewControllerAnimated: YES];
            [self refresh];
        });
    }
}
- (void)controller:(MTRDeviceController *)controller statusUpdate:(MTRCommissioningStatus)status{
    NSLog(@"readCommissioningInfo: %ld", (long)status);
    NSLog(@"readCommissioningInfo: %@", controller.controllerNodeID);
    int deviceStatus = (int)status;
    if (deviceStatus == 1) {
        [self updateCommissioningPhase:@"Operational network join succeeded"];
        [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepDeviceJoinsOperationalNetwork
                                                  details:@"Status: Success\nAction: Accessory reported successful operational network join."];
    }
    [self logCommissioningStatusUpdate:deviceStatus];
    if (deviceStatus == 2) {
        dispatch_async(dispatch_get_main_queue(), ^{
            // [SVProgressHUD dismiss];
            self->_commissioningDeviceProgressView.hidden = TRUE;
            backButton.enabled = YES;
            [self showAlertPopup:@"Something went wrong during commissioning. Please reset the device and try again."];
            [self refresh];
        });
    }else if (deviceStatus == 0){
        dispatch_async(dispatch_get_main_queue(), ^{
            // [SVProgressHUD dismiss];
            self->_commissioningDeviceProgressView.hidden = TRUE;
            backButton.enabled = YES;
            [self showAlertPopup:@"Device commissioning status Unknown.  Please try again."];
            [self refresh];
        });
    }
}

- (void)parseOptionalData:(MTRSetupPayload *)payload {
    NSLog(@"Payload vendorID %@", payload.vendorID);
    BOOL isSameVendorID = [payload.vendorID isEqualToNumber:[NSNumber numberWithInt:EXAMPLE_VENDOR_ID]];
    if (!isSameVendorID) {
        return;
    }
    
    NSArray * optionalInfo = [payload getAllOptionalVendorData:nil];
    for (MTROptionalQRCodeInfo * info in optionalInfo) {
        NSNumber * tag = info.tag;
        if (!tag) {
            continue;
        }
        BOOL isTypeString = [info.infoType isEqualToNumber:[NSNumber numberWithInt:MTROptionalQRCodeInfoTypeString]];
        if (!isTypeString) {
            return;
        }
        NSString * infoValue = info.stringValue;
        switch (tag.unsignedCharValue) {
            case EXAMPLE_VENDOR_TAG_IP:
                if ([infoValue length] > MAX_IP_LEN) {
                    NSLog(@"Unexpected IP String... %@", infoValue);
                }
                break;
        }
    }
}

// MARK: Rendez Vous

- (void)handleRendezVous:(MTRSetupPayload *)payload rawPayload:(NSString *)rawPayload {
    if (payload.rendezvousInformation == nil) {
        NSLog(@"Rendezvous Default");
        [self handleRendezVousDefault:rawPayload];
        return;
    }
    
    // TODO: This is a pretty broken way to handle a bitmask.
    switch ([payload.rendezvousInformation unsignedLongValue]) {
        case MTRDiscoveryCapabilitiesNone:
        case MTRDiscoveryCapabilitiesOnNetwork:
        case MTRDiscoveryCapabilitiesBLE:
            //[self handleRendezVousDefault:rawPayload];
        case MTRDiscoveryCapabilitiesAllMask:
            NSLog(@"Rendezvous Default");
            [self handleRendezVousDefault:rawPayload];
            break;
        case MTRDiscoveryCapabilitiesSoftAP:
            NSLog(@"Rendezvous Wi-Fi");
            [self handleRendezVousWiFi:[self getNetworkName:payload.discriminator]];
            break;
    }
}

- (NSString *)getNetworkName:(NSNumber *)discriminator {
    NSString * peripheralDiscriminator = [NSString stringWithFormat:@"%04u", discriminator.unsignedShortValue];
    NSString * peripheralFullName = [NSString stringWithFormat:@"%@%@", NETWORK_CHIP_PREFIX, peripheralDiscriminator];
    return peripheralFullName;
}

- (void)_restartMatterStack {
    self.chipController = MTRRestartController(self.chipController);
    dispatch_queue_t callbackQueue = dispatch_queue_create("com.csa.matter.qrcodevc.callback", DISPATCH_QUEUE_SERIAL);
    [self.chipController setDeviceControllerDelegate:self queue:callbackQueue];
}

- (void)handleRendezVousDefault:(NSString *)payload {
    NSError * error;
    uint64_t deviceID = MTRGetNextAvailableDeviceID();
    [self updateCommissioningPhase:@"BLE pairing"];
    [self.activityLogHelper logBLEPairingStartedWithDeviceId:deviceID];
    [self.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepBleConnectionSetup
                                              details:[NSString stringWithFormat:@"Triggered by: App\nDevice ID: %llu\nAction: Starting BLE connection for commissioning.", deviceID]];
    
    // restart the Matter Stack before pairing (for reliability + testing restarts)
    //[self _restartMatterStack];
    
    if ([self.chipController pairDevice:deviceID onboardingPayload:payload error:&error]) {
        deviceID++;
        MTRSetNextAvailableDeviceID(deviceID);
    }else{
        NSLog(@"EL");
        [self recordCommissioningError:error];
        [self.activityLogHelper logCommissioningGuideStepFailed:SILMatterCommissioningGuideStepBleConnectionSetup
                                                         reason:error.localizedDescription ?: @"Failed to start BLE pairing"];
        [self.activityLogHelper logBLEPairingFailedWithReason:error.localizedDescription ?: @"Failed to start BLE pairing"];
    }
}

- (void)handleRendezVousWiFi:(NSString *)name {
    [self.activityLogHelper logSoftAPRendezvousDetectedWithSsid:name];
    NSString * message = [NSString stringWithFormat:@"SSID: %@\n\nUse WiFi Settings to connect to it.", name];
    UIAlertController * alert = [UIAlertController alertControllerWithTitle:@"SoftAP Detected"
                                                                    message:message
                                                             preferredStyle:UIAlertControllerStyleActionSheet];
    UIAlertAction * cancelAction = [UIAlertAction actionWithTitle:@"Dismiss" style:UIAlertActionStyleCancel handler:nil];
    [alert addAction:cancelAction];
    [self presentViewController:alert animated:YES completion:nil];
}

// MARK: QR Code

- (BOOL)startScanning {
    NSError * error;
    AVCaptureDevice * captureDevice = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    
    AVCaptureDeviceInput * input = [AVCaptureDeviceInput deviceInputWithDevice:captureDevice error:&error];
    if (error) {
        NSLog(@"Could not setup device input: %@", [error localizedDescription]);
        [self.activityLogHelper logQRScannerFailedWithReason:error.localizedDescription ?: @"Could not setup camera input"];
        return NO;
    }
    
    AVCaptureMetadataOutput * captureMetadataOutput = [[AVCaptureMetadataOutput alloc] init];
    
    _captureSession = [[AVCaptureSession alloc] init];
    [_captureSession addInput:input];
    [_captureSession addOutput:captureMetadataOutput];
    
    if (!_captureSessionQueue) {
        _captureSessionQueue = dispatch_queue_create("captureSessionQueue", NULL);
    }
    
    [captureMetadataOutput setMetadataObjectsDelegate:self queue:_captureSessionQueue];
    [captureMetadataOutput setMetadataObjectTypes:[NSArray arrayWithObject: AVMetadataObjectTypeQRCode]];
    
    _videoPreviewLayer = [[AVCaptureVideoPreviewLayer alloc] initWithSession:_captureSession];
    [_videoPreviewLayer setVideoGravity: AVLayerVideoGravityResizeAspectFill];
    [_videoPreviewLayer setFrame: _qrView.layer.bounds];
    
    [_qrView.layer addSublayer:_videoPreviewLayer];
    
    [_captureSession startRunning];
    [self resetQRDetectionLoggingState];
    [self.activityLogHelper logQRScannerStarted];
    
    return YES;
}

- (void)displayQRCodeInSetupPayloadView:(MTRSetupPayload *)payload rawPayload:(NSString *)rawPayload error:(NSError *)error {
    if (error) {
        [self.activityLogHelper logQRPayloadParseFailedWithInputMethod:@"Camera" reason:error.localizedDescription ?: @"QR code is invalid"];
        [self showAlertPopup:@"QR code is invalid!"];
        [self refresh];
    } else {
        [self showPayload:payload rawPayload:rawPayload isManualCode:NO];
    }
}

- (void)scannedQRCode:(NSString *)qrCode {
    if (self.isProcessingScannedQR) {
        return;
    }
    self.isProcessingScannedQR = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self->_captureSession stopRunning];
        [self->_session invalidateSession];
    });
    [self.activityLogHelper logQRScannerStoppedWithReason:@"QR detected"];
    [self.activityLogHelper logQRPayloadParseStartedWithInputMethod:@"Camera"];
    MTRQRCodeSetupPayloadParser * parser = [[MTRQRCodeSetupPayloadParser alloc] initWithBase38Representation:qrCode];
    NSError * error;
    _setupPayload = [parser populatePayload: &error];
    NSLog(@" _setupPayload:-  %@", _setupPayload);
    // Show QR code info in popup
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1.0 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [self logParsedPayloadWithInputMethod:@"Camera" rawPayload:qrCode payload:self.setupPayload error:error];
        [self showQRCodeInfo: self.setupPayload strQrCode: qrCode error: error];
    });
}

- (void)captureOutput:(AVCaptureOutput *)captureOutput didOutputMetadataObjects:(NSArray *)metadataObjects fromConnection:(AVCaptureConnection *)connection {
    if (metadataObjects != nil && [metadataObjects count] > 0) {
        AVMetadataMachineReadableCodeObject * metadataObj = [metadataObjects objectAtIndex:0];
        if ([[metadataObj type] isEqualToString:AVMetadataObjectTypeQRCode]) {
            if (!self.didLogQRDetectionThisSession) {
                self.didLogQRDetectionThisSession = YES;
                [self.activityLogHelper logQRCodeDetectedWithRawPayload:[metadataObj stringValue] ?: @""];
            }
            [self scannedQRCode:[metadataObj stringValue]];
        }
    }
}

// MARK: Manual Code
- (void)displayManualCodeInSetupPayloadView:(MTRSetupPayload *)payload decimalString:(NSString *)decimalString withError:(NSError *)error {
    [self->_activityIndicator stopAnimating];
    self->_activityIndicator.hidden = YES;
    _commissioningDeviceProgressView.hidden = TRUE;
    backButton.enabled = YES;
    if (error) {
        [self.activityLogHelper logQRPayloadParseFailedWithInputMethod:@"Manual Code" reason:error.localizedDescription ?: @"Manual code parse failed"];
        [self showError:error];
    } else {
        [self logParsedPayloadWithInputMethod:@"Manual Code" rawPayload:decimalString payload:payload error:error];
        [self showPayload:payload rawPayload: decimalString isManualCode:YES];
    }
}

// MARK: IBActions

- (IBAction)cancelQRInfoPopup:(id)sender {
    _qrCodeInfoView.hidden = TRUE;
    [self.activityLogHelper logQRInfoCancelled];
    [self refresh];
}

- (IBAction)qrCodeInfoOkAction:(id)sender {
    _qrCodeInfoView.hidden = TRUE;
    [self.activityLogHelper logQRInfoConfirmed];
    [self commissioningOption:savedStrQrCode error:savedError];
}

- (IBAction)addDeviceNameAction:(id)sender {
    // add device name
    NSString *trimmedTextFieldText = [self.nameInputTextField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    
    if (![trimmedTextFieldText  isEqual: @""]){
        [self deviceSaveInLocalDB:deviceTypeAfterCommission nodeId:nodeIdAfterCommision deviceTitle:self.nameInputTextField.text isBinded:@"false"];
    }else{
        [self showAlertPopup:@"Please enter a device name."];
    }
}

- (IBAction)startScanningQRCode:(id)sender {
    [self scanningStartState];
    [self startScanning];
}

- (IBAction)stopScanningQRCode:(id)sender {
    [self.activityLogHelper logQRScannerStoppedWithReason:@"User stopped"];
    [self qrCodeInitialState];
}

- (IBAction)resetView:(id)sender {
    // reset the view and remove any preferences that were stored from scanning the QRCode
    [self manualCodeInitialState];
    [self qrCodeInitialState];
}

- (IBAction)readFromLedgerApi:(id)sender {
    
    NSLog(@"Clicked readFromLedger...");
    //    _readFromLedgerButton.hidden = YES;
    // [SVProgressHUD showWithStatus: @"Commissioning Device..."];
    _commissioningDeviceProgressView.hidden = false;
    backButton.enabled = NO;

}

- (IBAction)cancel_CommissionProcess:(id)sender {
    [self.activityLogHelper logCommissioningCancelled];
    [self qrCodeInitialState];
    [self refresh];
    [self cancelCommissioningProcess];
    
    [self.navigationController popViewControllerAnimated: YES];
}

// Enter Manual Code.
- (IBAction)enteredManualCode:(id)sender {
    NSError * error;
    NSString * qrString = _manualQrCodeTextField.text;
    [self.activityLogHelper logQRPayloadParseStartedWithInputMethod:@"Manual Code"];
    MTRQRCodeSetupPayloadParser * parser = [[MTRQRCodeSetupPayloadParser alloc] initWithBase38Representation:qrString];
    _setupPayload = [parser populatePayload: &error];
    if(_setupPayload == nil){
        [self.activityLogHelper logQRPayloadParseFailedWithInputMethod:@"Manual Code" reason:@"Manual QR code payload ID is invalid"];
        [self showAlertPopup:@"Manual QR code payload ID is invalid! Please enter a valid QR code payload ID."];
    }else{
        [self logParsedPayloadWithInputMethod:@"Manual Code" rawPayload:qrString payload:_setupPayload error:error];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self commissioningOption: qrString error: error];
        });
    }
}

- (void)getRequest:(NSString *)url vendorId:(NSString *)vendorId productId:(NSString *)productId {
    // [SVProgressHUD showWithStatus: @"Commissioning Device..."];
    _commissioningDeviceProgressView.hidden = false;
    backButton.enabled = NO;


    NSString * targetUrl = [NSString stringWithFormat:@"%@/%@/%@", url, vendorId, productId];
    NSMutableURLRequest * request = [[NSMutableURLRequest alloc] init];
    [request setHTTPMethod:@"GET"];
    [request setURL:[NSURL URLWithString:targetUrl]];
    
    [[[NSURLSession sharedSession]
      dataTaskWithRequest:request
      completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        NSString * myString = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        NSLog(@"Data received: %@", myString);
        self->_ledgerRespond = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
        //        [self getRequestCallback];
    }] resume];
}

- (NSString *)encodeStringTo64:(NSArray *)fromArray {
    NSData * jsonData = [NSJSONSerialization dataWithJSONObject:fromArray options:NSJSONWritingWithoutEscapingSlashes error:nil];
    NSString * base64String = [jsonData base64EncodedStringWithOptions:kNilOptions];
    return base64String;
}

// Commissioning Option
- (void)commissioningOption:(NSString *)strQrCode error:(NSError *)error {
    UIAlertController * alert=[UIAlertController alertControllerWithTitle:@"Commissioning"
                                                                  message:@"Select network mode"
                                                           preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction* threadButton = [UIAlertAction actionWithTitle:@"Thread"
                                                           style:UIAlertActionStyleDefault
                                                         handler:^(UIAlertAction * action)
                                   {
        isThread = @"THREAD";
        [self updateCommissioningPhase:@"Network mode selected"];
        [self.activityLogHelper logNetworkModeSelectedWithTransport:SILMatterCommissioningTransportThread];
        [self retrieveAndSendThreadCredentials:strQrCode error:error];
    }];
    UIColor *wifiThreadTextColor = UIColor.appNavigationPrimary;
    [threadButton setValue:wifiThreadTextColor forKey:@"titleTextColor"];
    
    UIAlertAction* wifiButton = [UIAlertAction actionWithTitle:@"Wi-Fi"
                                                         style:UIAlertActionStyleDefault
                                                       handler:^(UIAlertAction * action)
                                 {
        // CHANGE...
         [self postScanningQRCodeState];
        NSLog(@"you pressed No, thanks button");
        // call method whatever u need
        isThread = @"WIFI";
        [self updateCommissioningPhase:@"Network mode selected"];
        [self.activityLogHelper logNetworkModeSelectedWithTransport:SILMatterCommissioningTransportWifi];
        //        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, INDICATOR_DELAY), dispatch_get_main_queue(), ^{
        //            [self displayQRCodeInSetupPayloadView:self->_setupPayload rawPayload:strQrCode error:error];
        //        });
        
        [self retrieveAndSendWiFiCredentials:strQrCode error:error];
    }];
    [wifiButton setValue:wifiThreadTextColor forKey:@"titleTextColor"];
    
    UIAlertAction* cancelButton = [UIAlertAction actionWithTitle:@"Cancel"
                                                           style:UIAlertActionStyleDefault
                                                         handler:^(UIAlertAction * action) {
        NSLog(@"you pressed No, thanks button");
        [self.activityLogHelper logNetworkModeSelectionCancelled];
        [self refresh];
        // call method whatever u need
        [alert dismissViewControllerAnimated:YES completion:nil];
    }];
    [cancelButton setValue:[UIColor sil_siliconLabsRedColor] forKey:@"titleTextColor"];
    
    [alert addAction:wifiButton];
    [alert addAction:threadButton];
    [alert addAction:cancelButton];
    
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)deviceSaveInLocalDB:(NSNumber *)deviceTypeId nodeId:(NSNumber *)nodeid deviceTitle:(NSString *)deviceTitleValue isBinded: (NSString *) isBinded{
    NSString *transportLabel = [isThread isEqualToString:@"THREAD"] ? @"Thread" : @"Wi-Fi";
    SILMatterCommissioningTransport transport = [isThread isEqualToString:@"THREAD"] ? SILMatterCommissioningTransportThread : SILMatterCommissioningTransportWifi;
    [self.activityLogHelper logDeviceSavedWithNodeId:[nodeid unsignedLongLongValue]
                                               title:deviceTitleValue
                                          deviceType:[NSString stringWithFormat:@"%@", deviceTypeId]
                                           transport:transport];
    NSMutableDictionary * deviceDic = [[NSMutableDictionary alloc] init];
    [deviceDic setObject:deviceTypeId forKey:@"deviceType"];
    [deviceDic setObject:nodeid forKey:@"nodeId"];
    [deviceDic setObject:@1 forKey:@"endPoint"];
    [deviceDic setObject:@"1" forKey:@"isConnected"];
    [deviceDic setObject:deviceTitleValue forKey:@"title"];
    [deviceDic setObject:isBinded forKey:@"isBinded"];
    [deviceDic setObject:transportLabel forKey:@"commissioningTransport"];
    [deviceDic setObject:@"" forKey:@"connectedToDeviceType"];
    [deviceDic setObject:@"" forKey:@"connectedToDeviceName"];
    [deviceDic setObject:@"" forKey:@"connectedToNodeId"];
    [MKdeviceListTemp addObject:deviceDic];
    [[NSUserDefaults standardUserDefaults] setObject:MKdeviceListTemp forKey:@"saved_list"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    dispatch_async(dispatch_get_main_queue(), ^{
        // Go back to with payload and add device
        self->_addDeviceNameView.hidden = TRUE;
        [self.navigationController popViewControllerAnimated: YES];
    });
}

-(void) showAlertPopupForCancelCommission {
        
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Cancel Commission" message: @"If you cancel, commissioning will stop and it will redirect to the home screen. You need to restart board and try again." preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction *ok = [UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction * action) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.navigationController popViewControllerAnimated: YES];
        });
    }];
    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"Continue" style:UIAlertActionStyleCancel handler:nil];
    [alert addAction:cancel];

    [alert addAction:ok];
    [self presentViewController:alert animated:YES completion:nil];
}

// MARK: TextField Delegates

- (BOOL)textFieldShouldBeginEditing:(UITextField *)textField {
    _baseViewTopConstraint.constant = -200;
    return true;
}

- (BOOL)resignFirstResponder {
    _baseViewTopConstraint.constant = 0;
    return true;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    _baseViewTopConstraint.constant = 0;
    return YES;
}

@synthesize description;

@end

@implementation CHIPToolDeviceAttestationDelegate

- (instancetype)initWithViewController:(QRCodeViewController *)viewController {
    if (self = [super init]) {
        _viewController = viewController;
    }
    return self;
}

- (void)deviceAttestation:(MTRDeviceController *)controller failedForDevice:(void *)device error:(NSError * _Nonnull)error {
    self.viewController.attestationDidFail = YES;
    [self.viewController updateCommissioningPhase:@"Device attestation failed"];
    [self.viewController recordCommissioningError:error];
    [self.viewController.activityLogHelper logCommissioningGuideStepFailed:SILMatterCommissioningGuideStepDeviceAttestationAndCompliance
                                                                    reason:error.localizedDescription ?: @"Device attestation failed"];
    [self.viewController.activityLogHelper logDeviceAttestationFailedWithReason:error.localizedDescription ?: @"Device attestation failed"];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController * alertController = [UIAlertController
                                               alertControllerWithTitle:@"Device Attestation"
                                               message:@"Device Attestation failed for device under commissioning. Do you wish to continue pairing?"
                                               preferredStyle:UIAlertControllerStyleAlert];
        
        [alertController addAction:[UIAlertAction actionWithTitle:@"No"
                                                            style:UIAlertActionStyleDefault
                                                          handler:^(UIAlertAction * action) {
            [self.viewController.activityLogHelper logDeviceAttestationUserChoiceWithContinuePairing:NO];
            NSError * err;
            [controller continueCommissioningDevice:device
                           ignoreAttestationFailure:NO
                                              error:&err];
        }]];
        
        [alertController addAction:[UIAlertAction actionWithTitle:@"Continue"
                                                            style:UIAlertActionStyleDefault
                                                          handler:^(UIAlertAction * action) {
            [self.viewController.activityLogHelper logDeviceAttestationUserChoiceWithContinuePairing:YES];
            [self.viewController.activityLogHelper logCommissioningGuideStep:SILMatterCommissioningGuideStepDeviceAttestationAndCompliance
                                                                   details:@"Triggered by: App\nAction: Administrator chose to continue pairing after attestation failure."];
            NSError * err;
            [controller continueCommissioningDevice:device
                           ignoreAttestationFailure:YES
                                              error:&err];
        }]];
        
        [self.viewController presentViewController:alertController animated:YES completion:nil];
    });
}
@end

