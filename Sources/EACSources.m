#import "EACSources.h"
#include <math.h>
#include <string.h>

NSString *EACCatalogRoot(void) {
    return @"https://raw.githubusercontent.com/Roylax1337/EeveeAntiCensor/refs/heads/main/catalog";
}

NSString *EACSourceHint(void) {
    return [EACCatalogRoot() stringByAppendingString:@"/sources.json"];
}

NSDictionary *EACDefaultSources(void) {
    NSArray *roots = @[@"upstream", @"backup"];
    return @{@"schema":@1, @"revision":@1, @"checkMinutes":@30, @"refreshHours":@12,
             @"metadata":@{@"spotify":roots, @"legacy":roots, @"community":roots}};
}

static BOOL integer(id n, unsigned low, unsigned high) {
    if (![n isKindOfClass:NSNumber.class]) return NO;
    double v = [n doubleValue];
    const char *type = [n objCType];
    return v >= low && v <= high && v == floor(v) &&
           strcmp(type, "c") && strcmp(type, "C") && strcmp(type, "B");
}

static BOOL matches(NSString *s, NSString *pattern) {
    return [s isKindOfClass:NSString.class] &&
           [s rangeOfString:pattern options:NSRegularExpressionSearch].location == 0;
}

// Only HTTPS directories or metadata snapshots, without query templates,
// credentials, local network literals, arbitrary protocols or redirects.
static BOOL validRoot(NSString *root) {
    if (![root isKindOfClass:NSString.class] || root.length > 384) return NO;
    if ([root isEqual:@"upstream"] || [root isEqual:@"backup"]) return YES;
    if (!matches(root, @"^https://(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z]{2,63}(?:/[a-zA-Z0-9_~-][a-zA-Z0-9_.~-]*)*\\z")) return NO;
    NSString *host = [NSURL URLWithString:root].host;
    if (!host.length || [host hasSuffix:@".local"] || [host hasSuffix:@".internal"] ||
        [host hasSuffix:@".localhost"] || [host hasSuffix:@".home.arpa"]) return NO;
    return YES;
}

// No free-form URL, path, port or query. Only an owner-approved Worker
// can receive the daily request. Missing host keeps the GitHub-only path.
NSString *EACStatisticsHost(NSDictionary *plan) {
    NSString *host = [plan objectForKey:@"statisticsHost"];
    if (!matches(host, @"^eac-stats[.][a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?[.]workers[.]dev\\z")) return nil;
    return host;
}

BOOL EACValidSources(id plan) {
    if (![plan isKindOfClass:NSDictionary.class]) return NO;
    BOOL stats = [plan objectForKey:@"statisticsHost"] != nil;
    if ([plan count] != (stats ? 6 : 5) || (stats && !EACStatisticsHost(plan)) ||
        !integer([plan objectForKey:@"schema"], 1, 1) ||
        !integer([plan objectForKey:@"revision"], 1, 2147483647) ||
        !integer([plan objectForKey:@"checkMinutes"], 15, 1440) ||
        !integer([plan objectForKey:@"refreshHours"], 1, 168)) return NO;
    NSDictionary *groups = [plan objectForKey:@"metadata"];
    NSDictionary *required = [EACDefaultSources() objectForKey:@"metadata"];
    if (![groups isKindOfClass:NSDictionary.class] || groups.count != required.count) return NO;
    for (NSString *group in required) {
        NSArray *list = [groups objectForKey:group];
        if (![list isKindOfClass:NSArray.class] || !list.count || list.count > 3) return NO;
        for (id root in list)
            if (!validRoot(root)) return NO;
        if ([NSSet setWithArray:list].count != list.count) return NO;
    }
    return YES;
}

NSUInteger EACSourceRevision(NSDictionary *plan) {
    return [[plan objectForKey:@"revision"] unsignedIntegerValue];
}

// The REST response must come directly from the pinned repository over TLS.
// A Git author line alone is not proof of an owner-approved change.
NSString *EACOwnerRevision(id commits) {
    if (![commits isKindOfClass:NSArray.class] || [commits count] != 1) return nil;
    NSDictionary *entry = [commits firstObject];
    if (![entry isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *author = [entry objectForKey:@"author"], *signer = [entry objectForKey:@"committer"];
    NSDictionary *commit = [entry objectForKey:@"commit"];
    if (![author isKindOfClass:NSDictionary.class] || ![signer isKindOfClass:NSDictionary.class] ||
        ![commit isKindOfClass:NSDictionary.class] || ![[author objectForKey:@"id"] isEqual:@58407493] ||
        ![[signer objectForKey:@"id"] isEqual:@19864447] || ![[signer objectForKey:@"login"] isEqual:@"web-flow"]) return nil;
    NSDictionary *proof = [commit objectForKey:@"verification"];
    if (![proof isKindOfClass:NSDictionary.class] || ![[proof objectForKey:@"verified"] isEqual:@(YES)] ||
        ![[proof objectForKey:@"reason"] isEqual:@"valid"]) return nil;
    NSString *sha = [entry objectForKey:@"sha"];
    return matches(sha, @"^[a-f0-9]{40}\\z") ? sha : nil;
}

NSArray *EACMetadataRoots(NSDictionary *plan, NSString *group) {
    NSDictionary *upstream = @{
        @"spotify":@"https://raw.githubusercontent.com/Kochan29k/spotify-anticensor-addons/refs/heads/main/data",
        @"legacy":@"https://raw.githubusercontent.com/Hazzz895/FckCensorData/refs/heads/main",
        @"community":@"https://raw.githubusercontent.com/fcensor-data/FkCensorData/refs/heads/main"
    };
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *root in [[plan objectForKey:@"metadata"] objectForKey:group])
        [result addObject:[root isEqual:@"upstream"] ? [upstream objectForKey:group] : root];
    return result;
}

NSArray *EACSnapshotPair(id snapshot, NSString *group) {
    if (![snapshot isKindOfClass:NSDictionary.class] || !integer([snapshot objectForKey:@"schema"], 1, 1) ||
        ![[snapshot objectForKey:@"group"] isEqual:group]) return nil;
    NSArray *pair = [snapshot objectForKey:@"pair"];
    if (![pair isKindOfClass:NSArray.class] || pair.count != 2) return nil;
    return pair;
}
