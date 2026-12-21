//
//  AirQualityViewController.h
//  BlueGecko
//
//  Created by Mantosh Kumar on 07/02/25.
//  Copyright © 2025 SiliconLabs. All rights reserved.
//

#import <UIKit/UIKit.h>
#import <Matter/Matter.h>
#import <SVProgressHUD/SVProgressHUD.h>

@class SILMatterActivityLogHelper;
NS_ASSUME_NONNULL_BEGIN

@interface AirQualityViewController : UIViewController

@property (weak, nonatomic) IBOutlet UIView *bgView;
@property (weak, nonatomic) IBOutlet UILabel *airQualityValueLabel;
@property (weak, nonatomic) IBOutlet UIButton *refressButton;

@property (weak, nonatomic) IBOutlet UILabel *airQualityStatus;


@property (strong, nonatomic) NSNumber * nodeId;
@property (strong, nonatomic) NSNumber * endPoint;

@property (copy, nonatomic, nullable) NSString *deviceName;
@property (copy, nonatomic, nullable) NSString *deviceType;
@property (copy, nonatomic, nullable) NSString *commissioningTransport;
@property (nonatomic, strong, nullable) SILMatterActivityLogHelper *activityLogHelper;

@end

NS_ASSUME_NONNULL_END
