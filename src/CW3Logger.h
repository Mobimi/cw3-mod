#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, CW3LogLevel) {
    CW3LogLevelInfo = 0,
    CW3LogLevelWarn,
    CW3LogLevelError,
    CW3LogLevelHook,
    CW3LogLevelNet,
    CW3LogLevelCrash
};

@interface CW3Logger : NSObject

+ (instancetype)shared;

/// Initialize logs/ folder, open session log file, and install crash/exception handlers.
- (void)setup;

/// Write a formatted log line to logs/cw3client_<timestamp>.log and in-memory ring buffer.
- (void)log:(CW3LogLevel)level tag:(NSString *)tag format:(NSString *)fmt, ... NS_FORMAT_FUNCTION(3, 4);

/// Record hook installation status for the Debug tab & diagnostic report.
- (void)recordHook:(NSString *)hookName address:(uintptr_t)addr ok:(BOOL)ok detail:(NSString *)detail;

/// Full path to <AppDocuments>/logs
- (NSString *)logsDirectoryPath;

/// Full path to the active session log file
- (NSString *)currentLogFilePath;

/// Recent log lines for the in-app Debug console
- (NSArray<NSString *> *)recentLines;

/// Lines logged after the monotonic absolute index `since`. `outNext` receives the
/// index to pass on the following call; `outDropped` is YES when lines fell out of
/// the ring buffer before the caller could read them.
- (NSArray<NSString *> *)linesSince:(NSUInteger)since next:(NSUInteger *)outNext dropped:(BOOL *)outDropped;

/// Running counts since launch, for a live "errors/warnings so far" indicator in the Debug tab.
- (NSUInteger)errorCount;
- (NSUInteger)warnCount;

/// One-line ASLR/build summary ("ASLR slide: 0x... | Base: 0x... | iOS ... | <device>"),
/// the same info buildDiagnosticReport computes, usable without generating the full report.
- (NSString *)aslrSummaryLine;

/// Hook status summary dictionary: hookName -> @{ @"ok": @(BOOL), @"addr": @"0x...", @"detail": @"..." }
- (NSDictionary<NSString *, NSDictionary *> *)hookStatuses;

/// Build a full diagnostic/error report string (device, ASLR, hooks, errors, last 120 log lines)
- (NSString *)buildDiagnosticReport;

/// Flush current buffer to disk
- (void)flush;

/// Clear in-memory view (does not delete log file on disk)
- (void)clearMemoryBuffer;

@end

#define CW3LogInfo(_tag, _fmt, ...)  [[CW3Logger shared] log:CW3LogLevelInfo  tag:(_tag) format:(_fmt), ##__VA_ARGS__]
#define CW3LogWarn(_tag, _fmt, ...)  [[CW3Logger shared] log:CW3LogLevelWarn  tag:(_tag) format:(_fmt), ##__VA_ARGS__]
#define CW3LogErr(_tag, _fmt, ...)   [[CW3Logger shared] log:CW3LogLevelError tag:(_tag) format:(_fmt), ##__VA_ARGS__]
#define CW3LogHook(_tag, _fmt, ...)  [[CW3Logger shared] log:CW3LogLevelHook  tag:(_tag) format:(_fmt), ##__VA_ARGS__]
#define CW3LogNet(_tag, _fmt, ...)   [[CW3Logger shared] log:CW3LogLevelNet   tag:(_tag) format:(_fmt), ##__VA_ARGS__]
