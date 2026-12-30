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
    [next setObject:@(EACSourceRevision(next) + 1) forKey:@"revision"];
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

static NSDictionary *withAudio(id audio) {
    NSMutableDictionary *plan = [EACDefaultSources() mutableCopy];
    [plan setObject:@(EACSourceRevision(plan) + 1) forKey:@"revision"];
    [plan setObject:audio forKey:@"audio"];
    return plan;
}

static void audioTest(void) {
    NSDictionary *base = EACDefaultSources();
    NSMutableDictionary *old = [base mutableCopy];
    [old removeObjectForKey:@"audio"];
    [old setObject:@1 forKey:@"revision"];
    assert(EACValidSources(old) && EACOnlyAudioChanged(old, base));
    NSURL *legacy = [NSURL URLWithString:@"https://raw.githubusercontent.com/Hazzz895/FckCensorData/refs/heads/main/tracks/42"];
    NSURL *part = [NSURL URLWithString:@"https://raw.githubusercontent.com/fcensor-data/FkCensorData_7/refs/heads/main/tracks/123456789012345"];
    NSURL *other = [NSURL URLWithString:@"https://raw.githubusercontent.com/fcensor-data/FkCensorData_1/refs/heads/main/tracks/41"];
    NSString *one = @"https://media.example.org/one", *two = @"https://media.example.org/two";
    assert([EACAudioCandidates(old, legacy) isEqual:@[legacy]]);
    assert([EACAudioCandidates(base, part) isEqual:@[part]]);
    NSDictionary *plan = withAudio(@{@"legacy":@[@"upstream", one, two],
        @"community":@[two, @"upstream"], @"community_7":@[one]});
    assert(EACValidSources(plan) && EACOnlyAudioChanged(base, plan));
    assert(!EACOnlyAudioChanged(plan, base));
    NSArray *urls = EACAudioCandidates(plan, legacy);
    assert(urls.count == 3 && [urls.firstObject isEqual:legacy]);
    assert([[[urls objectAtIndex:1] absoluteString] isEqual:@"https://media.example.org/one/42"]);
    assert([[urls.lastObject absoluteString] isEqual:@"https://media.example.org/two/42"]);
    urls = EACAudioCandidates(plan, part);
    assert(urls.count == 1 && [[urls.firstObject absoluteString] isEqual:@"https://media.example.org/one/123456789012345"]);
    urls = EACAudioCandidates(plan, other);
    assert(urls.count == 2 && [[urls.firstObject absoluteString] isEqual:@"https://media.example.org/two/41"] &&
           [urls.lastObject isEqual:other]);
    assert([EACAudioCandidates(withAudio(@{@"legacy":@[one]}), part) isEqual:@[part]]);
    assert(!EACAudioCandidates(plan, [NSURL URLWithString:@"https://invalid.example.org/42"]).count);
    assert(!EACAudioCandidates(plan, [NSURL URLWithString:[legacy.absoluteString stringByAppendingString:@"?secret"]]).count);
    assert(!EACAudioCandidates(plan, nil).count);
    NSString *same = [legacy.absoluteString substringToIndex:legacy.absoluteString.length - @"/42".length];
    NSDictionary *duplicate = withAudio(@{@"legacy":@[@"upstream", same]});
    assert(EACValidSources(duplicate) && [EACAudioCandidates(duplicate, legacy) isEqual:@[legacy]]);
    for (id bad in @[@{}, @[], NSNull.null, @{@"unknown":@[one]}, @{@"community_x":@[two]},
                     @{@"community":@[]}, @{@"legacy":@"upstream"}, @{@"legacy":@[@"backup"]},
                     @{@"legacy":@[one, one]}, @{@"legacy":@[one, two, @"upstream", @"https://third.example.org"]},
                     @{@"legacy":@[@"https://example.org/manifest.json"]}])
        assert(!EACValidSources(withAudio(bad)));
    NSArray *owner = commit(@58407493, YES);
    check(base, plan, owner, plan, plan, YES, 3);
    check(base, plan, commit(@58407493, NO), nil, base, NO, 2);
    check(base, plan, commit(@1234, YES), nil, base, NO, 2);
    check(base, plan, owner, withAudio(@{@"legacy":@[@"backup"]}), base, NO, 3);
    NSMutableDictionary *combined = [plan mutableCopy];
    [combined setObject:@"eac-stats.demo.workers.dev" forKey:@"statisticsHost"];
    assert(EACValidSources(combined) && !EACOnlyAudioChanged(base, combined));
    [combined setObject:@1 forKey:@"unknown"];
    assert(!EACValidSources(combined));
    [old setObject:@(EACSourceRevision(plan) + 1) forKey:@"revision"];
    assert(EACOnlyAudioChanged(plan, old));
    check(plan, old, owner, old, old, YES, 3);
}

int main(void) {
    @autoreleasepool {
        NSDictionary *base = EACDefaultSources();
        id file = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@"catalog/sources.json"] options:0 error:NULL];
        assert(EACValidSources(file) && (EACSourceRevision(file) > EACSourceRevision(base) || [base isEqual:file]));
        audioTest();
        assert(EACValidSources(base) && !EACValidSources(nil) && !EACValidSources(@[]));
        NSString *host = @"https://catalog.example.org/v2/data";
        NSDictionary *next = custom(@[host, @"backup"]);
        assert(EACValidSources(next) && [[EACMetadataRoots(next, @"spotify") firstObject] isEqual:host]);
        for (id roots in @[@[], @[@"backup", @"backup"], @[[NSNull null]], @[@"https://example.org/"],
                           @[@"http://invalid.com"], @[@"https://user@example.com"], @[@"https://x.local"],
                           @[@"https://localhost"], @[@"https://127.0.0.1"], @[@"https://[::1]"],
                           @[@"https://example.com:8443"], @[@"https://example.com?q=a"], @[@"https://x.com/../y"],
                           @[@"https://x.com/#bad"], @[@"https://x.com/%00"], @[@"https://x.com\n"]]) {
            assert(!EACValidSources(custom(roots)));
            assert(!EACValidSources(withAudio(@{@"community":roots})));
        }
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
        [disabled setObject:@(EACSourceRevision(stats) + 1) forKey:@"revision"];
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
        puts("Catalog and audio routes, per-store overrides, owner verification, rollback and pair failover passed.");
    }
}
