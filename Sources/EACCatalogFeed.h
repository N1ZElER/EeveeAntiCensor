#pragma once
#import <Foundation/Foundation.h>

// All callbacks, including reader completions, run on the indexing queue.
typedef void (^EACDataResult)(NSData *data);
typedef void (^EACDocReader)(NSString *url, NSUInteger limit, EACDataResult result);
typedef BOOL (^EACPairValidator)(id first, id second);
typedef void (^EACPairResult)(id first, id second, BOOL backup);
void EACCheckSources(NSDictionary *active, EACDocReader reader, void (^done)(NSDictionary *, BOOL));
void EACFetchPair(NSDictionary *plan, NSString *group, EACDocReader reader,
                  EACPairValidator valid, EACPairResult done);
