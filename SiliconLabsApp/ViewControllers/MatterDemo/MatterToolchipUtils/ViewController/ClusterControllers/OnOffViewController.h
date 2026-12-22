
#import <Matter/Matter.h>
#import <UIKit/UIKit.h>
#import <SVProgressHUD/SVProgressHUD.h>

@class SILMatterActivityLogHelper;

NS_ASSUME_NONNULL_BEGIN

@interface OnOffViewController : UIViewController

@property (weak, nonatomic) IBOutlet UILabel *titleLabel;
@property (weak, nonatomic) IBOutlet UIImageView *clusterImage;
@property (weak, nonatomic) IBOutlet UIButton *onButton;
@property (weak, nonatomic) IBOutlet UIButton *offButton;
@property (weak, nonatomic) IBOutlet UIButton *toggleButton;
@property (strong, nonatomic) NSNumber * nodeId;
@property (strong, nonatomic) NSNumber * endPoint;
@property (copy, nonatomic, nullable) NSString *deviceName;
@property (copy, nonatomic, nullable) NSString *deviceType;
@property (copy, nonatomic, nullable) NSString *commissioningTransport;
@property (nonatomic, strong, nullable) SILMatterActivityLogHelper *activityLogHelper;

@property (weak, nonatomic) IBOutlet UILabel *deviceCurrentStatusLabel;
@end

NS_ASSUME_NONNULL_END
