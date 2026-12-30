#import "EACCatalogFeed.h"
#import "EACSources.h"

static id json(NSData *data) {
    return data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
}

void EACCheckSources(NSDictionary *active, EACDocReader reader, void (^done)(NSDictionary *, BOOL)) {
    // Raw is only a cheap change hint. Never activate its contents. Bind the
    // file to a verified owner edit and the immutable numeric repository ID.
    NSString *hint = [EACCatalogRoot() stringByAppendingString:@"/sources.json"];
    reader(hint, 16384, ^(NSData *data) {
        id candidate = json(data);
        if (EACValidSources(candidate) && [candidate isEqual:active]) {
            done(active, YES);
            return;
        }
        reader(@"https://api.github.com/repositories/1495111744/commits?sha=main&path=catalog/sources.json&per_page=1",
               262144, ^(NSData *response) {
            NSString *sha = EACOwnerRevision(json(response));
            if (!sha) { done(active, NO); return; }
            NSString *url = [@"https://api.github.com/repositories/1495111744/contents/catalog/sources.json?ref="
                             stringByAppendingString:sha];
            reader(url, 65536, ^(NSData *body) {
                id entry = json(body);
                NSString *encoded = [entry isKindOfClass:NSDictionary.class] ? [entry objectForKey:@"content"] : nil;
                if (![encoded isKindOfClass:NSString.class] || ![[entry objectForKey:@"type"] isEqual:@"file"] ||
                    ![[entry objectForKey:@"encoding"] isEqual:@"base64"]) { done(active, NO); return; }
                NSData *payload = [[NSData alloc] initWithBase64EncodedString:encoded options:NSDataBase64DecodingIgnoreUnknownCharacters];
                id plan = payload.length <= 16384 ? json(payload) : nil;
                if (EACValidSources(plan) && EACSourceRevision(plan) > EACSourceRevision(active)) done(plan, YES);
                else done(active, [active isEqual:plan]);
            });
        });
    });
}

static void fetch(NSArray *roots, NSUInteger i, NSString *group, EACDocReader read,
                  EACPairValidator valid, EACPairResult done) {
    if (i >= roots.count) { done(nil, nil, NO); return; }
    NSString *root = [roots objectAtIndex:i];
    BOOL backup = [root isEqual:@"backup"];
    void (^accept)(id, id) = ^(id first, id second) {
        if (first && second && valid(first, second)) done(first, second, backup);
        else fetch(roots, i + 1, group, read, valid, done);
    };
    if (backup || [root hasSuffix:@".json"]) {
        NSString *url = backup ? [NSString stringWithFormat:@"%@/backup/%@.json", EACCatalogRoot(), group] : root;
        read(url, 4000000, ^(NSData *data) {
            NSArray *pair = EACSnapshotPair(json(data), group);
            accept(pair.firstObject, pair.lastObject);
        });
        return;
    }
    // Never combine half of a failed pair with a different provider.
    BOOL primary = [group isEqual:@"spotify"];
    NSString *one = primary ? @"/merged.json" : @"/README.md";
    NSString *two = primary ? @"/spotify-matches.json" : @"/list_v2.json";
    __block id first = nil, second = nil;
    __block unsigned remaining = 2;
    read([root stringByAppendingString:one], 4000000, ^(NSData *data) {
        if (data) first = primary ? json(data) : [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (!--remaining) accept(first, second);
    });
    read([root stringByAppendingString:two], 4000000, ^(NSData *data) {
        second = json(data);
        if (!--remaining) accept(first, second);
    });
}

void EACFetchPair(NSDictionary *plan, NSString *group, EACDocReader read,
                  EACPairValidator valid, EACPairResult done) {
    fetch(EACMetadataRoots(plan, group), 0, group, read, valid, done);
}
