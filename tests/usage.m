#import "EACUsage.h"
#import "EACSources.h"
#include <assert.h>
#include <stdio.h>

// An isolated in-memory defaults store so the test cannot change preferences.
@interface TestSettings : NSUserDefaults {
    NSMutableDictionary *memory;
}
@end
@implementation TestSettings
- (id)init {
    if ((self = [super init])) memory = [NSMutableDictionary dictionary];
    return self;
}
- (NSInteger)integerForKey:(NSString *)key { return [[memory objectForKey:key] integerValue]; }
- (BOOL)boolForKey:(NSString *)key { return [[memory objectForKey:key] boolValue]; }
- (void)setInteger:(NSInteger)value forKey:(NSString *)key { [memory setObject:@(value) forKey:key]; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { [memory setObject:@(value) forKey:key]; }
@end

int main(void) {
    @autoreleasepool {
        NSUserDefaults *settings = [TestSettings new];
        NSMutableDictionary *plan = [EACDefaultSources() mutableCopy];
        NSString *version = @"1.0.0-beta.17";
        assert(EACUsageAllowed(settings));
        assert(!EACReserveUsage(plan, settings, 100, version));
        for (id host in @[@"https://eac-stats.demo.workers.dev", @"eac-stats.demo.workers.dev/x",
                          @"eac-stats.demo.workers.dev.bad", @"eac-stats.abc.workers.dev:1234",
                          @"eac-stats..workers.dev", @"eac-stats.abc.workers.dev\n", @123, NSNull.null]) {
            [plan setObject:host forKey:@"statisticsHost"];
            assert(!EACValidSources(plan) && !EACReserveUsage(plan, settings, 100, version));
        }
        [plan setObject:@"eac-stats.demo.workers.dev" forKey:@"statisticsHost"];
        [plan setObject:@2 forKey:@"revision"];
        assert(EACValidSources(plan));
        EACSetUsageAllowed(settings, NO);
        assert(!EACUsageAllowed(settings) && !EACReserveUsage(plan, settings, 100, version));
        EACSetUsageAllowed(settings, YES);
        NSURLRequest *r = EACReserveUsage(plan, settings, 100, version);
        assert([r.URL.absoluteString isEqual:@"https://eac-stats.demo.workers.dev/v1/sources.json"]);
        assert([r.HTTPMethod isEqual:@"POST"] && !r.HTTPBody && !r.HTTPShouldHandleCookies);
        assert([[r valueForHTTPHeaderField:@"X-EAC-Gap"] isEqual:@"0"]);
        assert([[r valueForHTTPHeaderField:@"X-EAC-Version"] isEqual:version]);
        assert(!EACReserveUsage(plan, settings, 100, version));
        assert(!EACReserveUsage(plan, settings, 99, version));
        // A failed attempt is not a successful first use.
        r = EACReserveUsage(plan, settings, 101, version);
        assert([[r valueForHTTPHeaderField:@"X-EAC-Gap"] isEqual:@"0"]);
        EACAcknowledgeUsage(settings, 101);
        r = EACReserveUsage(plan, settings, 102, version);
        assert([[r valueForHTTPHeaderField:@"X-EAC-Gap"] isEqual:@"1"]);
        EACSetUsageAllowed(settings, NO);
        EACAcknowledgeUsage(settings, 102);
        assert(!EACReserveUsage(plan, settings, 103, version));
        EACSetUsageAllowed(settings, YES);
        r = EACReserveUsage(plan, settings, 108, version);
        assert([[r valueForHTTPHeaderField:@"X-EAC-Gap"] isEqual:@"7"]);
        r = EACReserveUsage(plan, settings, 135, version);
        assert([[r valueForHTTPHeaderField:@"X-EAC-Gap"] isEqual:@"30"]);
        puts("Default, opt-out, host validation, UTC suppression, failure, late response and capped gap passed");
    }
}
