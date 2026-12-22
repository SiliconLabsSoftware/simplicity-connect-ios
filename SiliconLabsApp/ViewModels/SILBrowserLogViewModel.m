//
//  SILBrowserLogViewModel.m
//  BlueGecko
//
//  Created by Kamil Czajka on 21/02/2020.
//  Copyright © 2020 SiliconLabs. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "SILBrowserLogViewModel.h"
#import "NSString+SILBrowserNotifications.h"
#import "SILBluetoothBrowser+Constants.h"

@interface SILBrowserLogViewModel ()

@property (strong, nonatomic, readwrite) NSMutableArray<SILLogDataModel*>* allLogs;

@end

@implementation SILBrowserLogViewModel

#pragma mark - Initializers

+ (instancetype)sharedInstance {
    static SILBrowserLogViewModel *sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedInstance = [[SILBrowserLogViewModel alloc] init];
    });
    return sharedInstance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.filterLogText = EmptyText;
        self.logs = [[NSMutableArray alloc] init];
        self.allLogs = [[NSMutableArray alloc] init];
        [self setObserverRegisterLogNotification];
    }
    return self;
}

- (void)setObserverRegisterLogNotification {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(registerLogInViewModel:) name:SILNotificationRegisterLog object:nil];
}

- (void)postReloadLogTableViewNotification {
    [[NSNotificationCenter defaultCenter] postNotificationName:SILNotificationReloadLogTableView object:self userInfo:nil];
}

- (void)registerLogInViewModel:(NSNotification*)notification {
    NSDictionary* directory = notification.userInfo;
    NSString* title = directory[SILNotificationKeyTitle];
    NSString* subtitle = directory[SILNotificationKeySubtitle];
    if (title.length > 0) {
        [self appendLogWithTitle:title subtitle:subtitle ?: @""];
        return;
    }
    NSString* description = directory[SILNotificationKeyDescription];
    if (description.length == 0) {
        return;
    }
    SILLogDataModel* log = [[SILLogDataModel alloc] initWithDesctiption:description];
    [_allLogs addObject:log];
    [self filterLogs];
}

- (void)appendLogWithTitle:(NSString *)title subtitle:(NSString *)subtitle {
    if (title.length == 0) {
        return;
    }
    SILLogDataModel* log = [[SILLogDataModel alloc] init];
    log.timestamp = [self currentTimestamp];
    log.logTitle = title;
    log.logSubtitle = subtitle ?: @"";
    if (subtitle.length > 0) {
        log.logDescription = [NSString stringWithFormat:@"%@\n%@", title, subtitle];
    } else {
        log.logDescription = title;
    }
    [_allLogs addObject:log];
    [self filterLogs];
}

- (NSString *)currentTimestamp {
    NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
    [dateFormatter setDateFormat:@"HH:mm:ss.SSS"];
    return [dateFormatter stringFromDate:[NSDate date]];
}

- (void)clearLogs {
    _allLogs = [[NSMutableArray alloc] init];
    _logs = [[NSMutableArray alloc] init];
    [self postReloadLogTableViewNotification];
}

- (void)setFilterLogText:(NSString *)filterLogText {
    if (_filterLogText != filterLogText) {
        _filterLogText = filterLogText;
    }
    [self filterLogs];
}

- (void)filterLogs {
    _logs = [[NSMutableArray alloc] init];
    for (SILLogDataModel* log in _allLogs) {
        SILLogDataModel* copyLog = [[SILLogDataModel alloc] init];
        copyLog.logDescription = log.logDescription;
        copyLog.logTitle = log.logTitle;
        copyLog.logSubtitle = log.logSubtitle;
        copyLog.timestamp = log.timestamp;
        copyLog.partitionKey = log.partitionKey;
        [_logs addObject:copyLog];
    }

    if (![_filterLogText isEqualToString:EmptyText] && _filterLogText.length > 0) {
        NSPredicate *filterPredicate = [NSPredicate predicateWithFormat:
                                        @"(logDescription CONTAINS[cd] %@) OR (logTitle CONTAINS[cd] %@) OR (logSubtitle CONTAINS[cd] %@)",
                                        _filterLogText, _filterLogText, _filterLogText];
        [_logs filterUsingPredicate:filterPredicate];
    }

    [self postReloadLogTableViewNotification];
}

- (NSString*)getLogsString {
    NSMutableString* logsString = [[NSMutableString alloc] initWithString:ShareLogsTitle];
    for (SILLogDataModel* log in _logs) {
        [logsString appendString:[NSString stringWithFormat: @"%@", log.timestamp]];
        if (log.logTitle.length > 0) {
            [logsString appendString:[NSString stringWithFormat: @" %@", log.logTitle]];
            if (log.logSubtitle.length > 0) {
                [logsString appendString:[NSString stringWithFormat: @"\n%@", log.logSubtitle]];
            }
            [logsString appendString:@"\n"];
        } else {
            [logsString appendString:[NSString stringWithFormat: @" %@\n", log.logDescription]];
        }
    }
    
    return logsString;
}

@end
