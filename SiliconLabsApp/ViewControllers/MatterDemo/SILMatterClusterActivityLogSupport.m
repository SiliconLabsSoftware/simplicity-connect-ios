//
//  SILMatterClusterActivityLogSupport.m
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

#import "SILMatterClusterActivityLogSupport.h"
#import "BlueGecko-Swift.h"
#import <objc/runtime.h>

static const void *kSILMatterDidLogControlClosedKey = &kSILMatterDidLogControlClosedKey;

@interface UIViewController (SILMatterActivityLogBarButton)
- (void)sil_matterActivityLogBarButtonTapped:(UIBarButtonItem *)sender;
@end

@implementation UIViewController (SILMatterActivityLogBarButton)

- (void)sil_matterActivityLogBarButtonTapped:(UIBarButtonItem *)sender {
    SILDemoActivityLogViewController *logViewController = [SILDemoActivityLogViewController makeCurrentSessionViewController];
    [self.navigationController pushViewController:logViewController animated:YES];
}

@end

@implementation SILMatterClusterActivityLogSupport

+ (void)configureActivityLogBarButtonForViewController:(UIViewController *)viewController {
    if (viewController == nil) {
        return;
    }

    UIBarButtonItem *activityLogButton = [[UIBarButtonItem alloc] initWithImage:[UIImage imageNamed:@"logsIcon"]
                                                                           style:UIBarButtonItemStylePlain
                                                                          target:viewController
                                                                          action:@selector(sil_matterActivityLogBarButtonTapped:)];
    viewController.navigationItem.rightBarButtonItem = activityLogButton;
}

+ (void)configureClusterScreenForViewController:(UIViewController *)viewController
                                     deviceName:(NSString *)deviceName
                                     deviceType:(NSString *)deviceType {
    if (viewController == nil) {
        return;
    }

    [self configureActivityLogBarButtonForViewController:viewController];

    NSString *trimmedName = [deviceName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *navTitle = trimmedName.length > 0 ? trimmedName : [SILMatterActivityLogHelper deviceTypeNameFor:deviceType ?: @""];
    if (navTitle.length == 0) {
        navTitle = @"Device";
    }

    [viewController setLeftAlignedTitle:navTitle];
    viewController.navigationController.navigationBar.tintColor = UIColor.whiteColor;

    [self updateSessionLabelForClusterViewController:viewController deviceType:deviceType];
}

+ (void)updateSessionLabelForClusterViewController:(UIViewController *)viewController
                                        deviceType:(NSString *)deviceType {
    if (viewController == nil) {
        return;
    }

    id helperValue = [viewController valueForKey:@"activityLogHelper"];
    if (helperValue == nil || helperValue == [NSNull null]) {
        return;
    }

    NSString *resolvedDeviceType = deviceType;
    if (resolvedDeviceType.length == 0) {
        id deviceTypeValue = [viewController valueForKey:@"deviceType"];
        if ([deviceTypeValue isKindOfClass:[NSString class]]) {
            resolvedDeviceType = deviceTypeValue;
        }
    }
    if (resolvedDeviceType.length == 0) {
        return;
    }

    NSString *transport = nil;
    id transportValue = [viewController valueForKey:@"commissioningTransport"];
    if ([transportValue isKindOfClass:[NSString class]]) {
        transport = transportValue;
    }
    transport = [self resolvedCommissioningTransport:transport deviceType:resolvedDeviceType];

    SILMatterActivityLogHelper *helper = (SILMatterActivityLogHelper *)helperValue;
    [helper updateSubDemoLabelWithDeviceType:resolvedDeviceType commissioningTransport:transport];
}

+ (BOOL)sil_hasLoggedControlClosedForViewController:(UIViewController *)viewController {
    id flag = objc_getAssociatedObject(viewController, kSILMatterDidLogControlClosedKey);
    return [flag isKindOfClass:[NSNumber class]] && [flag boolValue];
}

+ (void)sil_setHasLoggedControlClosed:(BOOL)logged forViewController:(UIViewController *)viewController {
    if (viewController == nil) {
        return;
    }
    objc_setAssociatedObject(viewController,
                             kSILMatterDidLogControlClosedKey,
                             @(logged),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

+ (void)sil_runClosedActionOnce:(void (^)(void))closedAction
             forViewController:(UIViewController *)viewController {
    if (closedAction == nil || viewController == nil) {
        return;
    }
    if ([self sil_hasLoggedControlClosedForViewController:viewController]) {
        return;
    }
    [self sil_setHasLoggedControlClosed:YES forViewController:viewController];
    closedAction();
}

+ (void)handleViewDidDisappearForViewController:(UIViewController *)viewController
                                 closedAction:(void (^)(void))closedAction {
    if (viewController == nil) {
        return;
    }
    if (!viewController.isMovingFromParentViewController && !viewController.isBeingDismissed) {
        return;
    }
    [self sil_runClosedActionOnce:closedAction forViewController:viewController];
}

+ (void)handleWillMoveToParent:(UIViewController *)parent
            forViewController:(UIViewController *)viewController
                 closedAction:(void (^)(void))closedAction {
    if (viewController == nil || parent != nil) {
        return;
    }
    [self sil_runClosedActionOnce:closedAction forViewController:viewController];
}

/// Oven / Range Hood demos are Wi-Fi Matter appliances; restore label when saved_list lost transport.
+ (NSString *)resolvedCommissioningTransport:(NSString *)commissioningTransport
                                  deviceType:(NSString *)deviceType {
    NSString *trimmed = [commissioningTransport stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length > 0) {
        return trimmed;
    }
    if ([deviceType isEqualToString:@"122"] || [deviceType isEqualToString:@"123"]) {
        return @"Wi-Fi";
    }
    return commissioningTransport;
}

+ (void)logControlOpenedWithHelper:(SILMatterActivityLogHelper *)helper
                        deviceName:(NSString *)deviceName
                            nodeId:(NSNumber *)nodeId
                        deviceType:(NSString *)deviceType
           commissioningTransport:(NSString *)commissioningTransport {
    if (helper == nil || nodeId == nil) {
        return;
    }
    NSString *resolvedTransport = [self resolvedCommissioningTransport:commissioningTransport deviceType:deviceType];
    SILMatterCommissioningTransport transport = [SILMatterActivityLogHelper commissioningTransportFromLabel:resolvedTransport];
    NSString *screenTitle = [SILMatterActivityLogHelper controlScreenTitleForDeviceType:deviceType ?: @""];
    [helper logClusterControlOpenedWithScreenTitle:screenTitle
                                        deviceName:deviceName ?: @""
                                            nodeId:nodeId.unsignedLongLongValue
                                        deviceType:deviceType ?: @""
                                         transport:transport];
}

+ (void)logControlClosedWithHelper:(SILMatterActivityLogHelper *)helper
                         deviceType:(NSString *)deviceType {
    if (helper == nil) {
        return;
    }
    NSString *screenTitle = [SILMatterActivityLogHelper controlScreenTitleForDeviceType:deviceType ?: @""];
    [helper logClusterControlClosedWithScreenTitle:screenTitle];
}

+ (void)logDescriptorResultWithHelper:(SILMatterActivityLogHelper *)helper
                                error:(NSError *)error {
    if (helper == nil) {
        return;
    }
    if (error != nil) {
        [helper logMatterDeviceConnectionFailedWithReason:error.localizedDescription ?: @"Descriptor read failed"];
        return;
    }
    [helper logMatterDeviceConnected];
}

+ (void)logDisconnectedWithHelper:(SILMatterActivityLogHelper *)helper
                           nodeId:(NSNumber *)nodeId
                           reason:(NSString *)reason {
    if (helper == nil || nodeId == nil) {
        return;
    }
    [helper logMatterDeviceDisconnectedWithNodeId:nodeId.unsignedLongLongValue reason:reason];
}

@end
