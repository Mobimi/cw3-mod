#pragma once
#import <Foundation/Foundation.h>

/// DeepSeek Mod CW3 — records outgoing gameplay frames and replays them 250 ms apart.
/// Slot 0 = ENTRY (menu -> battle), slot 1 = NEXT (result screen -> next battle / retry).
/// Frames are stored as {cmd, params} where params is the bytes *after* the seq byte,
/// so every replay gets a freshly allocated session seq.
@interface DS3Macro : NSObject

+ (instancetype)shared;

#pragma mark - Learning

- (void)startLearning:(NSInteger)slot;
- (void)stopLearning;
- (BOOL)isLearning;
- (NSInteger)learningSlot;

/// Wire tap entry: decoded frame `[u16 cmd][1 byte seq][params...]`. Frames with a
/// noisy cmd (3, 4, 18, 72, 106, 268) are ignored; 40-frame cap per slot.
- (void)noteFrame:(const uint8_t *)plain length:(NSUInteger)len;

#pragma mark - Replay

/// Schedules the slot's frames on the main queue, 250 ms apart, and returns how many
/// frames will be sent. Safe to call from any thread; never blocks.
- (NSInteger)replaySlot:(NSInteger)slot;

- (void)setLoopOn:(BOOL)on;
- (BOOL)loopOn;

- (void)clearSlot:(NSInteger)slot;
- (NSInteger)frameCountForSlot:(NSInteger)slot;

/// One compact panel line, e.g. `MACRO entry=3f next=5f loop=ON last=12s`.
- (NSString *)statusLine;

/// One line per recorded frame: `slot=<n> cmd=<n> len=<n> hex=<params>`.
- (NSArray<NSString *> *)summary;

/// 10 Hz poll from DS3Exploits: watches battle end and fires the NEXT loop replay.
- (void)tick;

@end
