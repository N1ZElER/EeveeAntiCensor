#pragma once
#import <Foundation/Foundation.h>

// Immutable after validation. The catalog retains canonical names and IDs.
NSDictionary *EACDefaultSources(void);
BOOL EACValidSources(id plan);
NSUInteger EACSourceRevision(NSDictionary *plan);
NSString *EACOwnerRevision(id commits);
NSArray *EACMetadataRoots(NSDictionary *plan, NSString *group);
NSArray<NSURL *> *EACAudioCandidates(NSDictionary *plan, NSURL *canonical);
BOOL EACOnlyAudioChanged(NSDictionary *active, NSDictionary *plan);
NSArray *EACSnapshotPair(id snapshot, NSString *group);
NSString *EACCatalogRoot(void);
NSString *EACSourceHint(void);
NSString *EACStatisticsHost(NSDictionary *plan);
