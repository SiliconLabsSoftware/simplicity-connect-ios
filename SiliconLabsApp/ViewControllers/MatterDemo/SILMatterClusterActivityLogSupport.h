//
//  SILMatterClusterActivityLogSupport.h
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class SILMatterActivityLogHelper;

NS_ASSUME_NONNULL_BEGIN

@interface SILMatterClusterActivityLogSupport : NSObject

+ (void)configureActivityLogBarButtonForViewController:(UIViewController *)viewController;

+ (void)configureClusterScreenForViewController:(UIViewController *)viewController
                                     deviceName:(NSString * _Nullable)deviceName
                                     deviceType:(NSString * _Nullable)deviceType;

+ (void)handleViewDidDisappearForViewController:(UIViewController *)viewController
                                 closedAction:(void (^ _Nullable)(void))closedAction;

/// Call from `willMoveToParentViewController:` when `parent == nil` so leave is logged even if
/// `isMovingFromParentViewController` is unreliable for some navigation pops.
+ (void)handleWillMoveToParent:(UIViewController * _Nullable)parent
            forViewController:(UIViewController *)viewController
                 closedAction:(void (^ _Nullable)(void))closedAction;

+ (void)logControlOpenedWithHelper:(SILMatterActivityLogHelper * _Nullable)helper
                        deviceName:(NSString * _Nullable)deviceName
                            nodeId:(NSNumber * _Nullable)nodeId
                        deviceType:(NSString * _Nullable)deviceType
           commissioningTransport:(NSString * _Nullable)commissioningTransport;

+ (void)logControlClosedWithHelper:(SILMatterActivityLogHelper * _Nullable)helper
                         deviceType:(NSString * _Nullable)deviceType;

+ (void)logDescriptorResultWithHelper:(SILMatterActivityLogHelper * _Nullable)helper
                                error:(NSError * _Nullable)error;

+ (void)logDisconnectedWithHelper:(SILMatterActivityLogHelper * _Nullable)helper
                           nodeId:(NSNumber * _Nullable)nodeId
                           reason:(NSString *)reason;

@end

NS_ASSUME_NONNULL_END
