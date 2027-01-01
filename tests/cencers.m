// Standalone Foundation test. All input is JSON, no player or audio access.
#import "EACCatalog.h"
#import "EACSources.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static NSArray *readPair(NSString *file, NSString *group) {
    NSData *data = [NSData dataWithContentsOfFile:file];
    assert(data.length && data.length <= 4000000);
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    NSArray *pair = EACSnapshotPair(json, group);
    assert(pair.count == 2);
    return pair;
}

static NSArray *destinations(EACCatalog *index, NSURL *url) {
    return [index candidatesForURL:url originals:EACAudioCandidates(EACDefaultSources(), url)];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        assert(argc == 2 || (argc == 3 && !strcmp(argv[2], "--live")));
        NSArray *pair = readPair([NSString stringWithUTF8String:argv[1]], @"legacy");
        EACCencers *personal = [EACCencers fromPair:pair minimumCount:100];
        if (argc == 3) {
            assert(personal && personal.rows.count == personal.trackIDs.count);
            printf("Live Cencers %lu unique track IDs\n", (unsigned long)personal.trackIDs.count);
            return 0;
        }
        assert(personal.rows.count == 2319 && personal.trackIDs.count == 2319);
        assert(![EACCencers fromPair:@[] minimumCount:0]);
        assert(![EACCencers fromPair:pair minimumCount:2320]);
        assert([[EACCencers metadataURL] isEqual:
                @"https://raw.githubusercontent.com/N1ZElER/Cencers/refs/heads/eac-data/catalog/legacy.json"]);

        NSArray *spotify = readPair(@"catalog/backup/spotify.json", @"spotify");
        NSMutableArray *rows = [spotify.firstObject mutableCopy];
        NSMutableDictionary *lengths = [NSMutableDictionary dictionary];
        for (NSString *group in @[@"legacy", @"community"]) {
            NSString *file = [NSString stringWithFormat:@"catalog/backup/%@.json", group];
            NSArray *feed = readPair(file, group);
            [rows addObjectsFromArray:EACCommunityRows(feed.firstObject, feed.lastObject,
                                                      [group isEqual:@"legacy"], lengths)];
        }
        EACCatalog *base = [[EACCatalog alloc] initWithRows:rows matches:spotify.lastObject durations:lengths];
        EACCatalog *merged = [[EACCatalog alloc] initWithRows:rows matches:spotify.lastObject
                                                  durations:lengths cencers:personal];
        assert(![merged hasSameCencersRoutesAs:base]);
        assert([merged hasSameCencersRoutesAs:merged]);
        assert(merged.cencersCount == 2319 && merged.count > base.count);
        assert(base.cencersCount == 0);
        assert(merged.pairCount >= base.pairCount);
        NSString *sid = @"0000000000000000000000";
        NSArray *artists = @[@"3g0th2002", @"GoshaRarri"];
        assert(![base lookup:sid title:@"Бимер" artists:artists]);
        NSURL *url = [merged lookup:sid title:@"Бимер" artists:artists durationMS:146770];
        assert([url.lastPathComponent isEqual:@"800002002000003"]);
        assert(![merged lookup:sid title:@"Бимер" artists:@[@"Someone else"]]);
        NSArray<NSURL *> *own = destinations(merged, url);
        assert(own.count == 1 && [own.firstObject.absoluteString isEqual:
                @"https://raw.githubusercontent.com/N1ZElER/Cencers/refs/heads/eac-data/tracks/800002002000003"]);
        assert(![merged candidatesForURL:url originals:@[]].count);
        NSURL *untrusted = [NSURL URLWithString:@"https://example.org/tracks/800002002000003"];
        assert(![merged candidatesForURL:untrusted originals:@[untrusted]].count);

        NSUInteger shared = 0, untouched = 0, conflicts = 0;
        for (NSDictionary *row in spotify.firstObject) {
            NSURL *canonical = [NSURL URLWithString:row[@"url"]];
            NSArray<NSURL *> *targets = destinations(merged, canonical);
            assert([targets.lastObject isEqual:canonical]);
            if (![personal.trackIDs containsObject:row[@"id"]]) {
                assert(targets.count == 1);
                ++untouched;
            } else if (targets.count == 2) {
                assert([targets.firstObject.path hasPrefix:@"/N1ZElER/Cencers/refs/heads/eac-data/tracks/"]);
                assert([targets.firstObject.lastPathComponent isEqual:row[@"id"]]);
                ++shared;
            } else {
                assert(targets.count == 1 && [row[@"duration_ms"] isKindOfClass:NSNumber.class]);
                assert(fabs([row[@"duration_ms"] doubleValue] - [personal.durations[row[@"id"]] doubleValue]) >= 4000);
                ++conflicts;
            }
        }
        assert(shared && untouched && conflicts);
        printf("Cencers %lu, merged %lu (+%lu), shared %lu, untouched %lu, duration conflicts %lu\n",
               (unsigned long)merged.cencersCount, (unsigned long)merged.count,
               (unsigned long)(merged.count - base.count), (unsigned long)shared,
               (unsigned long)untouched, (unsigned long)conflicts);
    }
    return 0;
}
