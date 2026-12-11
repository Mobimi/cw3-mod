#import "DS3Macro.h"
#import "CW3Hooks.h"
#import "CW3Logger.h"
#import "CW3Offsets.h"
#include <string.h>

static const NSInteger kMacroSlotCap = 40;            // hard limit per slot
static const NSTimeInterval kMacroReplayGap = 0.25;   // 250 ms between replayed frames
static const NSTimeInterval kMacroLoopDelay = 3.0;    // wait after battle end before NEXT
static const NSInteger kMacroEntrySlot = 0;
static const NSInteger kMacroNextSlot = 1;

#pragma mark - Recorded frame

/// One captured outgoing frame: cmd plus params *after* the 1-byte session seq.
@interface DS3MacroFrame : NSObject
@property (nonatomic) int16_t cmd;
@property (nonatomic, strong) NSData *params;
@end

@implementation DS3MacroFrame
@end

#pragma mark - Private interface

@interface DS3Macro ()
/// Caller must hold @synchronized(self).
- (NSMutableArray<DS3MacroFrame *> *)framesLockedForSlot:(NSInteger)slot;
@end

#pragma mark - Helpers

/// Heartbeat/noise frames never carry the transition we want to learn.
static BOOL DS3IsNoiseCmd(int32_t cmd) {
    switch (cmd) {
        case 3: case 4: case 18: case 72: case 106: case 268:
            return YES;
        default:
            return NO;
    }
}

/// Allocates a fresh session seq, then hands `[seq][params]` to the game's frame sender.
/// Fails closed: without a live GameState there is no seq to bump, so nothing is sent.
static BOOL DS3SendRecordedFrame(int16_t cmd, NSData *params) {
    typedef void (*DS3FrameSendFn)(int, void *, int);
    uintptr_t fnAddr = CW3Offsets::resolveAddress(CW3Offsets::RVA_FRAME_SEND);
    uintptr_t gs = [[CW3Hooks shared] snapshot].gameStatePtr;
    if (!fnAddr || !gs) {
        CW3LogErr(@"MACRO", @"send cmd=%d skipped (fn=0x%lx gs=0x%lx)", (int)cmd,
                  (unsigned long)fnAddr, (unsigned long)gs);
        return NO;
    }

    uint8_t seq = 0;
    CW3Offsets::safeRead<uint8_t>(gs + CW3Offsets::GS_OFF_NET_SEQ, seq);
    seq = (uint8_t)(seq + 1);
    if (!CW3Offsets::safeWrite<uint8_t>(gs + CW3Offsets::GS_OFF_NET_SEQ, seq)) {
        CW3LogWarn(@"MACRO", @"seq write failed @0x%lx", (unsigned long)(gs + CW3Offsets::GS_OFF_NET_SEQ));
    }

    NSMutableData *buf = [NSMutableData dataWithLength:params.length + 1];
    uint8_t *p = (uint8_t *)buf.mutableBytes;
    if (!p) return NO;
    p[0] = seq;
    if (params.length) memcpy(p + 1, params.bytes, params.length);

    @try {
        ((DS3FrameSendFn)fnAddr)((int)cmd, p, (int)buf.length);
    } @catch (NSException *e) {
        CW3LogErr(@"MACRO", @"send cmd=%d threw: %@", (int)cmd, e.reason);
        return NO;
    }
    return YES;
}

/// Params as hex, truncated so one summary line stays readable in the panel.
static NSString *DS3HexPreview(NSData *data) {
    NSUInteger shown = MIN(data.length, (NSUInteger)64);
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSMutableString *hex = [NSMutableString stringWithCapacity:shown * 2 + 2];
    for (NSUInteger i = 0; i < shown; i++) [hex appendFormat:@"%02x", b[i]];
    if (data.length > shown) [hex appendString:@".."];
    return hex;
}

#pragma mark - DS3Macro

@implementation DS3Macro {
    NSMutableArray<NSMutableArray<DS3MacroFrame *> *> *_slots;
    BOOL _learning;
    NSInteger _learnSlot;
    BOOL _capWarned;
    BOOL _loopOn;
    BOOL _wasInBattle;
    NSTimeInterval _endAt;          // 0 = nothing armed; else battle-end timestamp
    NSTimeInterval _lastReplayAt;   // 0 = never replayed
}

+ (instancetype)shared {
    static DS3Macro *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[DS3Macro alloc] init]; });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _slots = [NSMutableArray arrayWithCapacity:2];
    for (NSInteger i = 0; i < 2; i++) [_slots addObject:[NSMutableArray array]];
    _learnSlot = kMacroEntrySlot;
    return self;
}

- (NSMutableArray<DS3MacroFrame *> *)framesLockedForSlot:(NSInteger)slot {
    if (slot != kMacroEntrySlot && slot != kMacroNextSlot) return nil;
    return [_slots objectAtIndex:(NSUInteger)slot];
}

#pragma mark - Learning

- (void)startLearning:(NSInteger)slot {
    if (slot != kMacroEntrySlot && slot != kMacroNextSlot) {
        CW3LogWarn(@"MACRO", @"startLearning: bad slot %ld", (long)slot);
        return;
    }
    @synchronized (self) {
        // Re-learning always starts from a clean slot, otherwise the 40-frame cap would
        // stay full and the recorder would silently record nothing.
        [[self framesLockedForSlot:slot] removeAllObjects];
        _learning = YES;
        _learnSlot = slot;
        _capWarned = NO;
    }
    CW3LogInfo(@"MACRO", @"learn start slot=%ld cap=%ld", (long)slot, (long)kMacroSlotCap);
}

- (void)stopLearning {
    NSInteger slot = kMacroEntrySlot;
    NSInteger count = 0;
    @synchronized (self) {
        if (!_learning) return;
        _learning = NO;
        slot = _learnSlot;
        count = (NSInteger)[[self framesLockedForSlot:slot] count];
    }
    CW3LogInfo(@"MACRO", @"learn stop slot=%ld frames=%ld", (long)slot, (long)count);
}

- (BOOL)isLearning {
    @synchronized (self) { return _learning; }
}

- (NSInteger)learningSlot {
    @synchronized (self) { return _learnSlot; }
}

- (void)noteFrame:(const uint8_t *)plain length:(NSUInteger)len {
    if (!plain || len < 3) return;   // need cmd(2) + seq(1)
    int16_t cmd = (int16_t)((uint16_t)plain[0] | ((uint16_t)plain[1] << 8));
    if (DS3IsNoiseCmd(cmd)) return;

    NSData *params = [NSData dataWithBytes:(plain + 3) length:(len - 3)];
    BOOL capped = NO;
    @synchronized (self) {
        if (!_learning) return;
        NSMutableArray<DS3MacroFrame *> *frames = [self framesLockedForSlot:_learnSlot];
        if ((NSInteger)frames.count >= kMacroSlotCap) {
            capped = !_capWarned;    // warn once per learning session
            _capWarned = YES;
        } else {
            DS3MacroFrame *frame = [[DS3MacroFrame alloc] init];
            frame.cmd = cmd;
            frame.params = params;
            [frames addObject:frame];
        }
    }
    if (capped) CW3LogWarn(@"MACRO", @"slot full (%ld frames), extra frames ignored", (long)kMacroSlotCap);
}

#pragma mark - Replay

- (NSInteger)replaySlot:(NSInteger)slot {
    NSArray<DS3MacroFrame *> *frames = nil;
    @synchronized (self) {
        frames = [[self framesLockedForSlot:slot] copy];
        if (frames.count) _lastReplayAt = [NSDate date].timeIntervalSince1970;
    }
    NSInteger count = (NSInteger)frames.count;
    if (count == 0) {
        CW3LogWarn(@"MACRO", @"replay slot=%ld has no frames", (long)slot);
        return 0;
    }

    NSMutableString *cmds = [NSMutableString string];
    NSInteger shown = MIN(count, (NSInteger)8);
    for (NSInteger i = 0; i < shown; i++) {
        DS3MacroFrame *frame = [frames objectAtIndex:(NSUInteger)i];
        if (i) [cmds appendString:@","];
        [cmds appendFormat:@"%d", (int)frame.cmd];
    }
    if (count > shown) [cmds appendFormat:@",+%ld", (long)(count - shown)];
    CW3LogInfo(@"MACRO", @"replay slot=%ld frames=%ld gap=250ms cmds=[%@]",
               (long)slot, (long)count, cmds);

    for (NSInteger i = 0; i < count; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                      (int64_t)((double)i * kMacroReplayGap * (double)NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            DS3MacroFrame *frame = [frames objectAtIndex:(NSUInteger)i];
            if (!DS3SendRecordedFrame(frame.cmd, frame.params)) {
                CW3LogWarn(@"MACRO", @"replay slot=%ld frame=%ld cmd=%d not sent",
                           (long)slot, (long)i, (int)frame.cmd);
            }
        });
    }
    return count;
}

#pragma mark - Loop

- (void)setLoopOn:(BOOL)on {
    // Turning the loop on always ends a learn session: leftover battle frames
    // would otherwise keep appending to the slot we are about to replay.
    if (on) [self stopLearning];
    BOOL inBattle = [[CW3Hooks shared] snapshot].inBattle;
    NSInteger nextFrames = 0;
    @synchronized (self) {
        _loopOn = on;
        _endAt = 0;              // arming is always anchored to a fresh battle end
        _wasInBattle = inBattle;
        nextFrames = (NSInteger)[[self framesLockedForSlot:kMacroNextSlot] count];
    }
    CW3LogInfo(@"MACRO", @"loop %@ (next slot: %ld frames)", on ? @"ON" : @"OFF", (long)nextFrames);
    if (on && nextFrames == 0) CW3LogWarn(@"MACRO", @"loop armed but slot 1 is empty - learn NEXT first");
}

- (BOOL)loopOn {
    @synchronized (self) { return _loopOn; }
}

- (void)tick {
    BOOL inBattle = [[CW3Hooks shared] snapshot].inBattle;
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    BOOL replayDue = NO;
    @synchronized (self) {
        if (!_loopOn) {
            _endAt = 0;              // loop off: nothing stays armed
        } else if (inBattle) {
            _endAt = 0;              // battle running: drop any stale arm
        } else if (_wasInBattle) {
            _endAt = now;            // falling edge: arm the 3 s delay exactly once
        }
        if (_loopOn && _endAt > 0 && now >= _endAt + kMacroLoopDelay) {
            _endAt = 0;              // consume -> one battle end yields at most one replay
            replayDue = YES;
        }
        _wasInBattle = inBattle;
    }
    if (!replayDue) return;

    if ([self replaySlot:kMacroNextSlot] <= 0) {
        CW3LogWarn(@"MACRO", @"loop: NEXT slot empty - turning loop off");
        [self setLoopOn:NO];
    }
}

#pragma mark - State

- (void)clearSlot:(NSInteger)slot {
    BOOL ok = NO;
    @synchronized (self) {
        NSMutableArray<DS3MacroFrame *> *frames = [self framesLockedForSlot:slot];
        if (frames) {
            [frames removeAllObjects];
            ok = YES;
        }
    }
    if (!ok) {
        CW3LogWarn(@"MACRO", @"clearSlot: bad slot %ld", (long)slot);
        return;
    }
    CW3LogInfo(@"MACRO", @"slot %ld cleared", (long)slot);
}

- (NSInteger)frameCountForSlot:(NSInteger)slot {
    @synchronized (self) { return (NSInteger)[[self framesLockedForSlot:slot] count]; }
}

- (NSString *)statusLine {
    NSInteger entry = 0, next = 0;
    BOOL loop = NO;
    NSTimeInterval last = 0;
    @synchronized (self) {
        entry = (NSInteger)[[self framesLockedForSlot:kMacroEntrySlot] count];
        next = (NSInteger)[[self framesLockedForSlot:kMacroNextSlot] count];
        loop = _loopOn;
        last = _lastReplayAt;
    }
    NSString *age = @"-";
    if (last > 0) {
        long secs = (long)([NSDate date].timeIntervalSince1970 - last);
        if (secs < 0) secs = 0;   // wall clock can jump backwards
        age = [NSString stringWithFormat:@"%lds", secs];
    }
    return [NSString stringWithFormat:@"MACRO entry=%ldf next=%ldf loop=%@ last=%@",
            (long)entry, (long)next, loop ? @"ON" : @"OFF", age];
}

- (NSArray<NSString *> *)summary {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSInteger slot = 0; slot < 2; slot++) {
        NSArray<DS3MacroFrame *> *frames = nil;
        @synchronized (self) { frames = [[self framesLockedForSlot:slot] copy]; }
        for (DS3MacroFrame *frame in frames) {
            [lines addObject:[NSString stringWithFormat:@"slot=%ld cmd=%d len=%lu hex=%@",
                              (long)slot, (int)frame.cmd,
                              (unsigned long)frame.params.length, DS3HexPreview(frame.params)]];
        }
    }
    return lines;
}

@end
