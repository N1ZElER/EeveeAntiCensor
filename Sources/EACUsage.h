#pragma once
#import <Foundation/Foundation.h>

// Called on the serial catalog queue. Both days are whole UTC days.
// Reading a plan or using a disabled installation never creates a visit.
BOOL EACUsageAllowed(NSUserDefaults *settings);
void EACSetUsageAllowed(NSUserDefaults *settings, BOOL enabled);
NSURLRequest *EACReserveUsage(NSDictionary *plan, NSUserDefaults *settings,
                             NSInteger day, NSString *version);
void EACAcknowledgeUsage(NSUserDefaults *settings, NSInteger day);
