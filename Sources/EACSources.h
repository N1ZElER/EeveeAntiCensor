#pragma once
#import <Foundation/Foundation.h>

// Immutable after validation. The catalog retains canonical names and IDs;
// the user's source policy only changes metadata destinations.
NSDictionary *EACDefaultSources(void);
BOOL EACValidSources(id plan);
NSUInteger EACSourceRevision(NSDictionary *plan);
NSString *EACOwnerRevision(id commits);
NSArray *EACMetadataRoots(NSDictionary *plan, NSString *group);
NSArray *EACSnapshotPair(id snapshot, NSString *group);
NSString *EACCatalogRoot(void);
