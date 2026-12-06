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

/// Hook status summary dictionary: hookName -> @{ @"ok": @(BOOL), @"addr": @"0x...", @"detail": @"..." }
- (NSDictionary<NSString *, NSDictionary *> *)hookStatuses;

/// Build a full diagnostic/error report string (device, ASLR, hooks, errors, last 120 log lines)
- (NSString *)buildDiagnosticReport;

/// Flush current buffer to disk
- (void)flush;

/// Clear in-memory view (does not delete log file on disk)
- (void)clearMemoryBuffer;

@end

#define CW3LogInfo(tag, fmt, ...)  [[CW3Logger shared] log:CW3LogLevelInfo  tag:tag format:fmt, ##__VA_ARGS__]
#define CW3LogWarn(tag, fmt, ...)  [[CW3Logger shared] log:CW3LogLevelWarn  tag:tag format:fmt, ##__VA_ARGS__]
#define CW3LogErr(tag, fmt, ...)   [[CW3Logger shared] log:CW3LogLevelError tag:tag format:fmt, ##__VA_ARGS__]
#define CW3LogHook(tag, fmt, ...)  [[CW3Logger shared] log:CW3LogLevelHook  tag:tag format:fmt, ##__VA_ARGS__]
#define CW3LogNet(tag, fmt, ...)   [[CW3Logger shared] log:CW3LogLevelNet   tag:tag format:fmt, ##__VA_ARGS__]
