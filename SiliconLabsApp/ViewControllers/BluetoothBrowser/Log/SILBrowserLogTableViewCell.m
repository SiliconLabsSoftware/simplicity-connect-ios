//
//  SILBrowserLogTableViewCell.m
//  BlueGecko
//
//  Created by Kamil Czajka on 29/01/2020.
//  Copyright © 2020 SiliconLabs. All rights reserved.
//

#import "SILBrowserLogTableViewCell.h"

@interface SILBrowserLogTableViewCell ()
@property (weak, nonatomic) IBOutlet UILabel *logDataTimeInformationLabel;
@property (weak, nonatomic) IBOutlet UILabel *logDescriptionLabel;

@end

@implementation SILBrowserLogTableViewCell

- (void)awakeFromNib {
    [super awakeFromNib];
    [self setApperance];
}

- (void)setApperance {
    [self setAppearanceForLogDataTimeInformationLabel];
    [self setAppearanceForLogDescriptionLabel];
}

- (void)setAppearanceForLogDataTimeInformationLabel {
    [self.logDataTimeInformationLabel setFont:[UIFont stolzlBoldWithSize:[UIFont getMiddleFontSize]]];
    self.logDataTimeInformationLabel.textColor = [UIColor sil_primaryTextColor];
}

- (void)setAppearanceForLogDescriptionLabel {
    [self.logDescriptionLabel setFont:[UIFont helveticaNeueWithSize:[UIFont getMiddleFontSize]]];
    self.logDescriptionLabel.textColor = [UIColor sil_primaryTextColor];
    self.logDescriptionLabel.lineBreakMode = NSLineBreakByWordWrapping;
    self.logDescriptionLabel.numberOfLines = 0;
    [self.logDescriptionLabel sizeToFit];
    [self.logDescriptionLabel layoutIfNeeded];
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
    [super setSelected:selected animated:animated];
}

- (void)setValues:(SILLogDataModel*)log {
    _logDataTimeInformationLabel.text = log.timestamp;
    if (log.logTitle.length > 0) {
        NSMutableAttributedString *attributed = [[NSMutableAttributedString alloc] init];
        NSDictionary *titleAttributes = @{
            NSFontAttributeName: [UIFont stolzlBoldWithSize:[UIFont getMiddleFontSize]],
            NSForegroundColorAttributeName: [UIColor sil_primaryTextColor]
        };
        [attributed appendAttributedString:[[NSAttributedString alloc] initWithString:log.logTitle attributes:titleAttributes]];
        if (log.logSubtitle.length > 0) {
            NSDictionary *subtitleAttributes = @{
                NSFontAttributeName: [UIFont helveticaNeueWithSize:[UIFont getMiddleFontSize]],
                NSForegroundColorAttributeName: [UIColor sil_primaryTextColor]
            };
            NSString *subtitleText = [NSString stringWithFormat:@"\n%@", log.logSubtitle];
            [attributed appendAttributedString:[[NSAttributedString alloc] initWithString:subtitleText attributes:subtitleAttributes]];
        }
        _logDescriptionLabel.attributedText = attributed;
    } else {
        _logDescriptionLabel.attributedText = nil;
        _logDescriptionLabel.text = log.logDescription;
    }
}

@end
