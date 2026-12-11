#import "CW3Logger.h"
#import "CW3Offsets.h"
#import <UIKit/UIKit.h>
#include <execinfo.h>
#include <signal.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <stdio.h>

static const NSUInteger kMaxRingBufferLines = 500;
static const NSUInteger kMaxSavedLogFiles   = 10;

static char g_crashLogPath[1024] = {0};

static const char *cw3SignalName(int sig) {
    switch (sig) {
        case SIGSEGV: return "SIGSEGV";
        case SIGBUS:  return "SIGBUS";
        case SIGABRT: return "SIGABRT";
        case SIGILL:  return "SIGILL";
        default:      return "UNKNOWN";
    }
}

static void cw3SignalHandler(int sig) {
    if (g_crashLogPath[0] != '\0') {
        int fd = open(g_crashLogPath, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd >= 0) {
            const char *hdr = "\n=== [CRASH] FATAL SIGNAL CAUGHT ===\n";
            write(fd, hdr, strlen(hdr));
            char sigBuf[192];
            // ASLR slide/base are written here (not just in the session log) so that
            // a crash_*.log saved off-device is self-contained for mapping backtrace
            // addresses back to RVAs in the IDA database (CW3.i64, base 0x100000000).
            unsigned long slide = (unsigned long)CW3Offsets::getImageSlide();
            unsigned long base  = slide + 0x100000000UL;
            int n = snprintf(sigBuf, sizeof(sigBuf),
                              "Signal: %d (%s)\nASLR slide: 0x%lx\nImage base: 0x%lx\nBacktrace:\n",
                              sig, cw3SignalName(sig), slide, base);
            if (n > 0) write(fd, sigBuf, (size_t)n);
            void *frames[64];
            int count = backtrace(frames, 64);
            backtrace_symbols_fd(frames, count, fd);
            close(fd);
        }
    }
    signal(sig, SIG_DFL);
    raise(sig);
}

static void cw3ExceptionHandler(NSException *exception) {
    [[CW3Logger shared] log:CW3LogLevelCrash
                        tag:@"CRASH"
                     format:@"Uncaught NSException: %@ | Reason: %@\nStack:\n%@",
                            exception.name, exception.reason,
                            [exception.callStackSymbols componentsJoinedByString:@"\n"]];
    [[CW3Logger shared] flush];
}

@interface CW3Logger ()
@property (nonatomic, strong) dispatch_queue_t ioQueue;
@property (nonatomic, strong) NSMutableArray<NSString *> *ringBuffer;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *hooks;
@property (nonatomic, strong) NSString *logsDir;
@property (nonatomic, strong) NSString *sessionFilePath;
@property (nonatomic, strong) NSFileHandle *fileHandle;
@property (nonatomic, strong) NSDateFormatter *timeFmt;
@property (nonatomic, assign) NSUInteger errorCount;
@property (nonatomic, assign) NSUInteger warnCount;
@property (nonatomic, assign) NSUInteger totalLines;   // monotonic index of the next line
@end

@implementation CW3Logger

+ (instancetype)shared {
    static CW3Logger *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[CW3Logger alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _ioQueue = dispatch_queue_create("com.minermc.cw3client.logger", DISPATCH_QUEUE_SERIAL);
        _ringBuffer = [NSMutableArray arrayWithCapacity:kMaxRingBufferLines];
        _hooks = [NSMutableDictionary dictionary];
        _timeFmt = [[NSDateFormatter alloc] init];
        _timeFmt.dateFormat = @"HH:mm:ss.SSS";
    }
    return self;
}

- (void)setup {
    NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *docs = paths.firstObject ?: NSTemporaryDirectory();
    self.logsDir = [docs stringByAppendingPathComponent:@"logs"];

    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *err = nil;
    [fm createDirectoryAtPath:self.logsDir withIntermediateDirectories:YES attributes:nil error:&err];

    NSDateFormatter *fnFmt = [[NSDateFormatter alloc] init];
    fnFmt.dateFormat = @"yyyyMMdd_HHmmss";
    NSString *stamp = [fnFmt stringFromDate:[NSDate date]];
    self.sessionFilePath = [self.logsDir stringByAppendingPathComponent:
                            [NSString stringWithFormat:@"cw3client_%@.log", stamp]];

    NSString *crashPath = [self.logsDir stringByAppendingPathComponent:
                           [NSString stringWithFormat:@"crash_%@.log", stamp]];
    strlcpy(g_crashLogPath, crashPath.UTF8String, sizeof(g_crashLogPath));

    [fm createFileAtPath:self.sessionFilePath contents:nil attributes:nil];
    self.fileHandle = [NSFileHandle fileHandleForWritingAtPath:self.sessionFilePath];
    [self.fileHandle seekToEndOfFile];

    [self pruneOldLogs];
    [self installCrashHandlers];

    [self log:CW3LogLevelInfo tag:@"INIT" format:@"=== CW3Client v3.0.0 ULTIMATE session started ==="];
    [self log:CW3LogLevelInfo tag:@"INIT" format:@"Logs dir: %@", self.logsDir];
    [self log:CW3LogLevelInfo tag:@"INIT" format:@"ASLR slide: 0x%lx | ImageBase: 0x%lx",
        (unsigned long)CW3Offsets::getImageSlide(),
        (unsigned long)(CW3Offsets::getImageSlide() + 0x100000000ULL)];
    if (err) {
        [self log:CW3LogLevelError tag:@"INIT" format:@"Failed creating logs dir: %@", err.localizedDescription];
    }
}

- (void)pruneOldLogs {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *files = [fm contentsOfDirectoryAtPath:self.logsDir error:nil];
    [self prune:files withPrefix:@"cw3client_" inDir:fm];
    // Crash logs were previously never pruned, so logs/ could grow without bound
    // after repeated crashes on a long-lived install. Cap them the same way.
    [self prune:files withPrefix:@"crash_" inDir:fm];
}

- (void)prune:(NSArray<NSString *> *)allFiles withPrefix:(NSString *)prefix inDir:(NSFileManager *)fm {
    NSMutableArray<NSString *> *matched = [NSMutableArray array];
    for (NSString *fn in allFiles) {
        if ([fn hasPrefix:prefix] && [fn hasSuffix:@".log"]) {
            [matched addObject:fn];
        }
    }
    [matched sortUsingSelector:@selector(compare:)];
    while (matched.count > kMaxSavedLogFiles) {
        NSString *oldest = matched.firstObject;
        [fm removeItemAtPath:[self.logsDir stringByAppendingPathComponent:oldest] error:nil];
        [matched removeObjectAtIndex:0];
    }
}

- (void)installCrashHandlers {
    NSSetUncaughtExceptionHandler(&cw3ExceptionHandler);
    signal(SIGSEGV, cw3SignalHandler);
    signal(SIGBUS,  cw3SignalHandler);
    signal(SIGABRT, cw3SignalHandler);
    signal(SIGILL,  cw3SignalHandler);
}

static NSString *levelTag(CW3LogLevel lvl) {
    switch (lvl) {
        case CW3LogLevelInfo:  return @"INFO";
        case CW3LogLevelWarn:  return @"WARN";
        case CW3LogLevelError: return @"ERR ";
        case CW3LogLevelHook:  return @"HOOK";
        case CW3LogLevelNet:   return @"NET ";
        case CW3LogLevelCrash: return @"CRSH";
    }
    return @"INFO";
}

- (void)log:(CW3LogLevel)level tag:(NSString *)tag format:(NSString *)fmt, ... {
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);

    dispatch_async(self.ioQueue, ^{
        if (level == CW3LogLevelError || level == CW3LogLevelCrash) self.errorCount++;
        if (level == CW3LogLevelWarn) self.warnCount++;

        NSString *ts = [self.timeFmt stringFromDate:[NSDate date]];
        NSString *line = [NSString stringWithFormat:@"[%@][%@][%@] %@", ts, levelTag(level), tag ?: @"APP", msg];

        [self.ringBuffer addObject:line];
        if (self.ringBuffer.count > kMaxRingBufferLines) {
            [self.ringBuffer removeObjectAtIndex:0];
        }
        self.totalLines = self.totalLines + 1;

        if (self.fileHandle) {
            NSData *data = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
            @try {
                [self.fileHandle writeData:data];
            } @catch (NSException *ignored) { (void)ignored; }
        }
    });
}

- (void)recordHook:(NSString *)hookName address:(uintptr_t)addr ok:(BOOL)ok detail:(NSString *)detail {
    dispatch_async(self.ioQueue, ^{
        self.hooks[hookName] = @{
            @"ok": @(ok),
            @"addr": [NSString stringWithFormat:@"0x%lx", (unsigned long)addr],
            @"detail": detail ?: @""
        };
    });
    [self log:(ok ? CW3LogLevelHook : CW3LogLevelError)
          tag:@"HOOK"
       format:@"%@ @ 0x%lx -> %@ (%@)", hookName, (unsigned long)addr, ok ? @"OK" : @"FAIL", detail ?: @"-"];
}

- (NSString *)logsDirectoryPath { return self.logsDir ?: @""; }
- (NSString *)currentLogFilePath { return self.sessionFilePath ?: @""; }

- (NSArray<NSString *> *)recentLines {
    __block NSArray<NSString *> *copy = nil;
    dispatch_sync(self.ioQueue, ^{ copy = [self.ringBuffer copy]; });
    return copy ?: @[];
}

- (NSArray<NSString *> *)linesSince:(NSUInteger)since next:(NSUInteger *)outNext dropped:(BOOL *)outDropped {
    __block NSArray<NSString *> *slice = @[];
    __block NSUInteger next = since;
    __block BOOL dropped = NO;
    dispatch_sync(self.ioQueue, ^{
        NSUInteger total = self.totalLines;
        NSUInteger count = self.ringBuffer.count;
        NSUInteger firstAbs = total > count ? total - count : 0;
        NSUInteger from = since;
        if (from < firstAbs) { from = firstAbs; dropped = YES; }
        if (from > total) from = total;
        NSUInteger start = from - firstAbs;
        if (start <= count) {
            slice = [self.ringBuffer subarrayWithRange:NSMakeRange(start, count - start)];
        }
        next = total;
    });
    if (outNext) *outNext = next;
    if (outDropped) *outDropped = dropped;
    return slice;
}

- (NSDictionary<NSString *, NSDictionary *> *)hookStatuses {
    __block NSDictionary *copy = nil;
    dispatch_sync(self.ioQueue, ^{ copy = [self.hooks copy]; });
    return copy ?: @{};
}

// NOTE: deliberately NOT dispatch_sync'd onto ioQueue — log: increments these
// from inside a block already running on ioQueue, so synchronizing here would
// deadlock whenever this is called from that same queue. A possibly-stale
// read by a few ms is fine for a UI counter.
- (NSUInteger)errorCount { return _errorCount; }
- (NSUInteger)warnCount  { return _warnCount; }

- (NSString *)aslrSummaryLine {
    UIDevice *dev = [UIDevice currentDevice];
    uintptr_t slide = CW3Offsets::getImageSlide();
    return [NSString stringWithFormat:@"ASLR slide: 0x%lx | Base: 0x%lx | iOS %@ | %@",
            (unsigned long)slide, (unsigned long)(slide + 0x100000000ULL), dev.systemVersion, dev.model];
}

- (void)flush {
    dispatch_sync(self.ioQueue, ^{
        @try { [self.fileHandle synchronizeFile]; } @catch (NSException *ignored) { (void)ignored; }
    });
}

- (void)clearMemoryBuffer {
    dispatch_async(self.ioQueue, ^{ [self.ringBuffer removeAllObjects]; });
}

- (NSString *)buildDiagnosticReport {
    [self flush];
    NSMutableString *r = [NSMutableString string];
    UIDevice *dev = [UIDevice currentDevice];
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];

    [r appendString:@"=== CW3Client Diagnostic Report ===\n"];
    [r appendFormat:@"Bundle: %@ (v%@)\n", info[@"CFBundleIdentifier"], info[@"CFBundleShortVersionString"]];
    [r appendFormat:@"Device: %@ | iOS %@\n", dev.model, dev.systemVersion];
    [r appendFormat:@"ASLR Slide: 0x%lx\n", (unsigned long)CW3Offsets::getImageSlide()];
    [r appendFormat:@"Log File: %@\n", self.sessionFilePath ?: @"(none)"];
    [r appendFormat:@"Errors: %lu | Warnings: %lu\n\n", (unsigned long)self.errorCount, (unsigned long)self.warnCount];

    [r appendString:@"--- Hook Status ---\n"];
    NSDictionary *hooks = [self hookStatuses];
    for (NSString *k in [[hooks allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *h = hooks[k];
        [r appendFormat:@"  [%@] %@ @ %@ (%@)\n",
            [h[@"ok"] boolValue] ? @"OK  " : @"FAIL", k, h[@"addr"], h[@"detail"]];
    }

    [r appendString:@"\n--- Recent Logs (last 120) ---\n"];
    NSArray<NSString *> *lines = [self recentLines];
    NSUInteger start = lines.count > 120 ? (lines.count - 120) : 0;
    for (NSUInteger i = start; i < lines.count; i++) {
        [r appendFormat:@"%@\n", lines[i]];
    }
    return r;
}

@end
