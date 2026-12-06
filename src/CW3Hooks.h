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

/// Install native C++ hooks (StateManager::update, GameState::sendNetCmd)
- (void)installNativeHooks;

/// Called from hooked bzGameMainView::mainLoop to step combat modifiers & snapshot telemetry
- (void)onBattleTick:(uintptr_t)gameState;

/// Trigger a native GameState::sendNetCmd(gameState, cmdId) safely on main thread
- (BOOL)dispatchNetCommand:(int32_t)cmdId reason:(NSString *)reason;

/// Current live telemetry for the Debug tab
- (CW3RuntimeSnapshot)snapshot;

@end
