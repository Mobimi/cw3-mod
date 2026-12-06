#pragma once
#import <Foundation/Foundation.h>
#include <stdint.h>

typedef struct {
    uintptr_t gameStatePtr;
    int32_t sceneId;
    int32_t battleMode;
    int32_t activeAllies;
    int32_t activeEnemies;
    int32_t lastNetCmdId;
    uint64_t tickCount;
} CW3RuntimeSnapshot;

@interface CW3Hooks : NSObject

+ (instancetype)shared;

/// Called right before original -[bzGameMainView mainLoop] (e.g., Instant Full Mana pre-clamp).
- (void)onMainLoopBeforeTick:(id)gameMainView;

/// Called from swizzled -[bzGameMainView mainLoop] on every frame (pure ObjC, no Substrate).
- (void)onMainLoopAfterTick:(id)gameMainView;

/// Step combat modifiers & snapshot telemetry on the live GameState*.
- (void)onBattleTick:(uintptr_t)gameState;

/// Trigger native GameState::sendNetCmd(gameState, cmdId) safely on main thread.
- (BOOL)dispatchNetCommand:(int32_t)cmdId reason:(NSString *)reason;

/// One-tap battle actions (client-side).
- (void)instantWinBattle;
- (void)pushbackEnemies;
- (void)triggerMeteorStorm;
- (void)resetCameraZoom;

/// Current live telemetry for the Debug tab.
- (CW3RuntimeSnapshot)snapshot;

@end
