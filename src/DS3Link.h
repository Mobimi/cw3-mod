#pragma once
#import <Foundation/Foundation.h>

/// CW3 DeepSeek link — a tiny token-gated HTTP server that lives inside the game
/// process, plus a UDP discovery beacon so the laptop-side MCP bridge can find
/// the phone without typing an IP.
///
/// Read-only routes (/info /state /log /shot /hooks) are always available to a
/// caller that presents the token. Mutating routes (/mem /act /cfg /enc) exist so
/// live offsets and one-tap actions can be probed without a reinstall.
///
/// Security: the listener is plaintext HTTP on the LAN and the token is broadcast
/// in the beacon. Anyone on the same network who can see the beacon can drive the
/// game. Treat it as a lab tool for a home network, not for public Wi-Fi.
@interface DS3Link : NSObject

+ (instancetype)shared;

/// Bind the listener and start the beacon. Safe to call more than once.
- (void)start;
- (void)stop;

/// "8791 tok=ab12cd34ef567890 ip=192.168.1.7" — for logs and the panel.
- (NSString *)statusLine;

/// Bound port, or 0 when the listener is not up.
@property (nonatomic, readonly) NSInteger port;
/// Per-launch random token required in the X-CW3-Token header.
@property (nonatomic, copy, readonly) NSString *token;

@end
