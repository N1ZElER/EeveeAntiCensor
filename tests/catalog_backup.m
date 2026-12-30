// Compare normalized snapshots with the live parser, without any media access.
#import "EACCatalog.h"
#include <assert.h>
#include <stdio.h>
static NSData *readFile(NSString *root, NSString *name) {
    NSData *data = [NSData dataWithContentsOfFile:[root stringByAppendingPathComponent:name]];
    assert(data.length);
    return data;
}
static id parse(NSData *data) {
    id result = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    assert(result);
    return result;
}
int main(int argc, char **argv) {
    @autoreleasepool {
        assert(argc == 3);
        NSString *fixtures = [NSString stringWithUTF8String:argv[1]];
        NSString *output = [NSString stringWithUTF8String:argv[2]];
        for (NSString *group in @[@"spotify", @"legacy", @"community"]) {
            NSDictionary *snapshot = parse(readFile(output, [group stringByAppendingString:@".json"]));
            NSArray *pair = [snapshot objectForKey:@"pair"];
            NSData *one = readFile(fixtures, [group stringByAppendingString:@".first"]);
            id two = parse(readFile(fixtures, [group stringByAppendingString:@".second"]));
            if ([group isEqual:@"spotify"]) {
                assert([parse(one) isEqual:pair.firstObject] && [two isEqual:pair.lastObject]);
                EACCatalog *index = [[EACCatalog alloc] initWithRows:pair.firstObject matches:pair.lastObject];
                printf("spotify: %lu records, %lu ID matches\n", (unsigned long)index.count, (unsigned long)index.pairCount);
                assert(index.count >= 100 && index.pairCount >= 100);
                continue;
            }
            BOOL html = [group isEqual:@"legacy"];
            NSString *text = [[NSString alloc] initWithData:one encoding:NSUTF8StringEncoding];
            NSMutableDictionary *d1 = [NSMutableDictionary dictionary], *d2 = [NSMutableDictionary dictionary];
            NSArray *rows = EACCommunityRows(text, two, html, d1);
            NSArray *backup = EACCommunityRows(pair.firstObject, pair.lastObject, html, d2);
            NSArray *albums = EACCommunityAlbums(text, two, html);
            NSArray *alt = EACCommunityAlbums(pair.firstObject, pair.lastObject, html);
            printf("%s: rows %lu/%lu, albums %lu/%lu, durations %lu/%lu\n", group.UTF8String,
                (unsigned long)rows.count, (unsigned long)backup.count, (unsigned long)albums.count,
                (unsigned long)alt.count, (unsigned long)d1.count, (unsigned long)d2.count);
            fflush(stdout);
            assert(rows.count && [rows isEqual:backup] && [albums isEqual:alt] && [d1 isEqual:d2]);
        }
    }
}
