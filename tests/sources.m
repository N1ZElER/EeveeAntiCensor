// Offline tests. The document reader below never creates a network request.
#import "EACSources.h"
#import "EACCatalogFeed.h"
#include <assert.h>
#include <stdio.h>

static NSData *encode(id value) {
    return [NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
}

static NSDictionary *custom(id roots) {
    NSMutableDictionary *next = [EACDefaultSources() mutableCopy];
    [next setObject:@2 forKey:@"revision"];
    NSMutableDictionary *metadata = [[next objectForKey:@"metadata"] mutableCopy];
    [metadata setObject:roots forKey:@"spotify"];
    [next setObject:metadata forKey:@"metadata"];
    return next;
}

static NSArray *commit(NSNumber *author, BOOL verified) {
    return @[@{@"author":@{@"id":author}, @"committer":@{@"id":@19864447, @"login":@"web-flow"},
               @"commit":@{@"verification":@{@"verified":@(verified), @"reason":@"valid"}},
               @"sha":@"1234567890123456789012345678901234567890"}];
}

static void check(NSDictionary *active, id hint, NSArray *history, id pinned,
                  NSDictionary *expected, BOOL verified, int requests) {
    __block int calls = 0, replies = 0;
    EACCheckSources(active, ^(NSString *url, NSUInteger limit, EACDataResult reply) {
        ++calls;
        if (calls == 1) {
            assert([url hasSuffix:@"/catalog/sources.json"] && limit == 16384);
            reply(hint ? encode(hint) : nil);
        } else if (calls == 2) {
            assert([url containsString:@"/repositories/1495111744/commits?sha=main&path=catalog/sources.json&per_page=1"]);
            reply(history ? encode(history) : nil);
        } else {
            assert(calls == 3 && [url hasSuffix:[@"?ref=" stringByAppendingString:EACOwnerRevision(history)]]);
            reply(encode(@{@"type":@"file", @"encoding":@"base64", @"content":[encode(pinned) base64EncodedStringWithOptions:0]}));
        }
    }, ^(NSDictionary *result, BOOL ok) {
        ++replies;
        assert([result isEqual:expected] && ok == verified);
    });
    assert(replies == 1 && calls == requests);
}

static void pairTest(NSArray *roots, BOOL firstOK, BOOL secondOK, NSString *backupGroup, BOOL expectSuccess, int requests) {
    __block int calls = 0, replies = 0;
    EACFetchPair(custom(roots), @"spotify", ^(NSString *url, NSUInteger limit, EACDataResult reply) {
        assert(limit == 4000000);
        ++calls;
        if ([url hasSuffix:@"/backup/spotify.json"] || [url isEqual:@"https://catalog.example.org/s.json"]) {
            reply(encode(@{@"schema":@1, @"group":backupGroup, @"pair":@[@[@"backup"], @[@"backup"]]}));
        } else if ([url hasSuffix:@"/merged.json"]) {
            reply(firstOK ? encode(@[@"live"]) : nil);
        } else {
            assert([url hasSuffix:@"/spotify-matches.json"]);
            reply(secondOK ? encode(@[@"live"]) : encode(@[]));
        }
    }, ^BOOL(id left, id right) {
        return [left count] && [right count];
    }, ^(id left, id right, BOOL reserve) {
        ++replies;
        if (!expectSuccess) { assert(!left && !right && !reserve); return; }
        assert([left isEqual:right] && [left count] == 1);
        assert([[left firstObject] isEqual:requests == 2 ? @"live" : @"backup"]);
        assert(reserve == (requests != 2 && ![roots.firstObject hasSuffix:@".json"]));
    });
    assert(replies == 1 && calls == requests);
}

int main(void) {
    @autoreleasepool {
        NSDictionary *base = EACDefaultSources();
        id file = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@"catalog/sources.json"] options:0 error:NULL];
        assert(EACValidSources(file) && (EACSourceRevision(file) > 1 || [base isEqual:file]));
        assert(EACValidSources(base) && !EACValidSources(nil) && !EACValidSources(@[]));
        NSString *host = @"https://catalog.example.org/v2/data";
        NSDictionary *next = custom(@[host, @"backup"]);
        assert(EACValidSources(next) && [[EACMetadataRoots(next, @"spotify") firstObject] isEqual:host]);
        for (id roots in @[@[], @[@"backup", @"backup"], @[[NSNull null]], @[@"https://example.org/"],
                           @[@"http://invalid.com"], @[@"https://user@example.com"], @[@"https://x.local"],
                           @[@"https://localhost"], @[@"https://127.0.0.1"], @[@"https://[::1]"],
                           @[@"https://example.com:8443"], @[@"https://example.com?q=a"], @[@"https://x.com/../y"],
                           @[@"https://x.com/#bad"], @[@"https://x.com/%00"], @[@"https://x.com\n"]])
            assert(!EACValidSources(custom(roots)));
        for (id rev in @[@0, @(YES), @1.5, @"2", @2147483648]) {
            NSMutableDictionary *bad = [base mutableCopy];
            [bad setObject:rev forKey:@"revision"];
            assert(!EACValidSources(bad));
        }
        NSArray *owner = commit(@58407493, YES);
        check(base, base, nil, nil, base, YES, 1);
        check(base, nil, nil, nil, base, NO, 2);
        check(base, next, commit(@58407493, NO), nil, base, NO, 2);
        check(base, next, commit(@1234, YES), nil, base, NO, 2);
        check(base, next, owner, next, next, YES, 3);
        NSMutableDictionary *stats = [next mutableCopy];
        [stats setObject:@"eac-stats.demo.workers.dev" forKey:@"statisticsHost"];
        check(base, stats, commit(@1234, YES), nil, base, NO, 2);
        check(base, stats, owner, next, next, YES, 3);
        check(base, stats, owner, stats, stats, YES, 3);
        NSMutableDictionary *disabled = [base mutableCopy];
        [disabled setObject:@3 forKey:@"revision"];
        check(stats, disabled, owner, disabled, disabled, YES, 3);
        check(base, next, owner, custom(@[@"file:///tmp"]), base, NO, 3);
        check(base, custom(@[@"https://fake.example"]), owner, next, next, YES, 3);
        check(next, base, owner, base, next, NO, 3);
        check(next, base, owner, custom(@[@"backup"]), next, NO, 3);
        NSArray *normal = @[@"upstream", @"backup"];
        pairTest(normal, YES, YES, @"spotify", YES, 2);
        pairTest(normal, NO, YES, @"spotify", YES, 3);
        pairTest(normal, YES, NO, @"spotify", YES, 3);
        pairTest(normal, YES, NO, @"legacy", NO, 3);
        pairTest(@[@"backup", @"upstream"], NO, NO, @"spotify", YES, 1);
        pairTest(@[@"https://catalog.example.org/s.json"], NO, NO, @"spotify", YES, 1);
        puts("Catalog routing, owner verification, rollback rejection and pair failover passed.");
    }
}
