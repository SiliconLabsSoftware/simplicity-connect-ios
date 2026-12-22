//
//  SILConnectedLightingViewController.h
//  SiliconLabsApp
//
//  Created by jamaal.sedayao on 10/31/17.
//  Copyright © 2017 SiliconLabs. All rights reserved.
//

#import <UIKit/UIKit.h>
@class SILCentralManager;
@class CBPeripheral;

@interface SILConnectedLightingViewController : UIViewController

@property (strong, nonatomic) SILCentralManager *centralManager;
@property (strong, nonatomic) CBPeripheral *connectedPeripheral;
@property (assign, nonatomic) BOOL enteredFromWifiCommissioning;
@property (copy, nonatomic, nullable) NSString *wifiCommissioningAccessPointName;

@end
