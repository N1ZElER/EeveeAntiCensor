#import "EACUsage.h"
#import "EACSources.h"

static NSString *const disabledKey = @"EACUsageDisabled";
static NSString *const attemptedKey = @"EACUsageAttemptDay";
static NSString *const countedKey = @"EACUsageCountedDay";

BOOL EACUsageAllowed(NSUserDefaults *settings) {
    return ![settings boolForKey:disabledKey];
}

void EACSetUsageAllowed(NSUserDefaults *settings, BOOL enabled) {
    [settings setBool:!enabled forKey:disabledKey];
}

NSURLRequest *EACReserveUsage(NSDictionary *plan, NSUserDefaults *settings,
                             NSInteger day, NSString *version) {
    if (!EACUsageAllowed(settings) || day <= 0 || !version.length) return nil;
    NSString *host = EACStatisticsHost(plan);
    if (!host) return nil;
    NSInteger previous = [settings integerForKey:countedKey];
    NSInteger attempt = [settings integerForKey:attemptedKey];
    if (day <= MAX(attempt, previous)) return nil;
    // 0 = first report, 30 = at least 30 days. No timestamp or stable ID.
    NSInteger gap = previous > 0 ? MIN(30, day - previous) : 0;
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://%@/v1/sources.json", host]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:3];
    [request setHTTPMethod:@"POST"];
    [request setHTTPShouldHandleCookies:NO];
    [request setValue:@"EAC" forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"*" forHTTPHeaderField:@"Accept-Language"];
    [request setValue:[@(gap) stringValue] forHTTPHeaderField:@"X-EAC-Gap"];
    [request setValue:version forHTTPHeaderField:@"X-EAC-Version"];
    // Reserve before starting. Never retry a potentially accepted POST today.
    [settings setInteger:day forKey:attemptedKey];
    return request;
}

void EACAcknowledgeUsage(NSUserDefaults *settings, NSInteger day) {
    if (EACUsageAllowed(settings) && [settings integerForKey:attemptedKey] == day)
        [settings setInteger:day forKey:countedKey];
}
