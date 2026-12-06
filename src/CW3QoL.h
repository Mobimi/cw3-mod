#pragma once
#import <Foundation/Foundation.h>

typedef void (^CW3QoLProgressBlock)(NSInteger done, NSInteger total, NSString *statusText);

@interface CW3QoL : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) BOOL isRunning;

/// Cancel any currently running batch queue
- (void)cancelQueue;

/// Run Multi-Sell batch over a list of candidate IDs, automatically skipping locked IDs
- (void)runMultiSell:(NSArray<NSNumber *> *)candidateIds
             isSkill:(BOOL)isSkill
            progress:(CW3QoLProgressBlock)progress;

/// Claim all completed Daily Quests & Mailbox items using safe paced queue
- (void)runBatchClaimMailAndQuests:(CW3QoLProgressBlock)progress;

/// Quick Enhance batch (feeds unlocked fodder IDs into targetId)
- (void)runQuickEnhanceTarget:(NSInteger)targetId
                    fodderIds:(NSArray<NSNumber *> *)fodderIds
                     progress:(CW3QoLProgressBlock)progress;

/// Save/Load a named Team Preset
- (void)saveTeamPreset:(NSString *)name unitIds:(NSArray<NSNumber *> *)unitIds;
- (NSArray<NSNumber *> *)loadTeamPreset:(NSString *)name;

@end
