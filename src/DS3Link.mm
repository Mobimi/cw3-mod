#import "DS3Link.h"
#import "CW3Logger.h"
#import "CW3Hooks.h"
#import "DS3Config.h"
#import "DS3Macro.h"
#import "DS3Exploits.h"
#import "CW3Offsets.h"

#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <unistd.h>
#import <fcntl.h>
#import <errno.h>
#import <pthread.h>
#import <stdlib.h>
#import <string.h>
#import <strings.h>
#import <time.h>

// ============================================================================
// Constants
// ============================================================================

static const int    kLinkFirstPort   = 8791;   // first port tried; up to kLinkPortTries
static const int    kLinkPortTries   = 5;
static const uint16_t kBeaconPort    = 8792;
static const size_t kMaxRequestBytes = 512 * 1024;
static const size_t kMaxReadBytes    = 64 * 1024;

// ============================================================================
// State (plain C so the worker threads can touch it without ObjC ivar rules)
// ============================================================================

static struct {
    int    listenFD;
    volatile int running;
    NSInteger port;
    time_t startedAt;
    unsigned long long requests;
} g_link = { -1, 0, 0, 0, 0 };

static char g_token[24] = {0};
static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;

static void *ds3ServerThread(void *ctx);
static void *ds3BeaconThread(void *ctx);

// ============================================================================
// Small helpers
// ============================================================================

static void ds3SendAll(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    int stalls = 0;
    while (len > 0) {
        ssize_t n = send(fd, p, len, 0);
        if (n > 0) {
            stalls = 0;
            p += (size_t)n;
            len -= (size_t)n;
            continue;
        }
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) && stalls++ < 50) {
            usleep(20 * 1000);
            continue;
        }
        return;
    }
}

static NSString *ds3HexString(const void *bytes, size_t len) {
    const uint8_t *b = (const uint8_t *)bytes;
    static const char *digits = "0123456789abcdef";
    NSMutableString *s = [NSMutableString stringWithCapacity:len * 2];
    for (size_t i = 0; i < len; i++) {
        char pair[3] = { digits[b[i] >> 4], digits[b[i] & 0xf], 0 };
        [s appendString:[NSString stringWithUTF8String:pair]];
    }
    return s;
}

static NSData *ds3DataFromHex(NSString *hex) {
    NSMutableData *out = [NSMutableData data];
    NSUInteger n = hex.length;
    int hi = -1;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [hex characterAtIndex:i];
        int v;
        if (c >= '0' && c <= '9') v = (int)(c - '0');
        else if (c >= 'a' && c <= 'f') v = (int)(c - 'a' + 10);
        else if (c >= 'A' && c <= 'F') v = (int)(c - 'A' + 10);
        else continue; // skip spaces, commas, 0x prefixes
        if (hi < 0) { hi = v; continue; }
        uint8_t byte = (uint8_t)((hi << 4) | v);
        [out appendBytes:&byte length:1];
        hi = -1;
    }
    return out;
}

/// Accepts a JSON number, or a string of hex digits ("0x…" prefix optional).
static BOOL ds3ParseU64(id value, uintptr_t *out) {
    if ([value isKindOfClass:[NSNumber class]]) {
        *out = (uintptr_t)[(NSNumber *)value unsignedLongLongValue];
        return YES;
    }
    if (![value isKindOfClass:[NSString class]]) return NO;
    NSString *s = [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (s.length == 0) return NO;
    BOOL hex = [s hasPrefix:@"0x"] || [s hasPrefix:@"0X"];
    if (!hex) return NO;   // addresses are always hex; avoids 0x123 being read as 123 decimal
    unsigned long long v = 0;
    NSScanner *sc = [NSScanner scannerWithString:[s substringFromIndex:2]];
    if (![sc scanHexLongLong:&v] || !sc.isAtEnd) return NO;
    *out = (uintptr_t)v;
    return YES;
}

static BOOL ds3ReadMem(uintptr_t addr, void *buf, size_t len) {
    if (addr == 0 || len == 0) return NO;
    vm_size_t got = 0;
    kern_return_t kr = vm_read_overwrite(mach_task_self(), (vm_address_t)addr,
                                         (vm_size_t)len, (vm_address_t)buf, &got);
    return kr == KERN_SUCCESS && got == (vm_size_t)len;
}

static BOOL ds3WriteMem(uintptr_t addr, const void *buf, size_t len) {
    if (addr == 0 || len == 0) return NO;
    uint8_t probe = 0;
    if (!ds3ReadMem(addr, &probe, 1)) return NO;
    kern_return_t kr = vm_write(mach_task_self(), (vm_address_t)addr,
                                (vm_offset_t)buf, (mach_msg_type_number_t)len);
    if (kr == KERN_SUCCESS) return YES;
    if (kr == KERN_PROTECTION_FAILURE) {
        if (vm_protect(mach_task_self(), (vm_address_t)addr, (vm_size_t)len, FALSE,
                       VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) {
            return NO;
        }
        return vm_write(mach_task_self(), (vm_address_t)addr,
                        (vm_offset_t)buf, (mach_msg_type_number_t)len) == KERN_SUCCESS;
    }
    return NO;
}

/// Run `block` on the main queue from any thread (never deadlocks on main).
static void ds3OnMain(dispatch_block_t block) {
    if ([NSThread isMainThread]) { block(); return; }
    dispatch_sync(dispatch_get_main_queue(), block);
}

static NSData *ds3JSON(id obj) {
    if (![NSJSONSerialization isValidJSONObject:obj]) {
        return [@"{\"ok\":0,\"err\":\"unserializable\"}" dataUsingEncoding:NSUTF8StringEncoding];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
    if (!data) return [@"{\"ok\":0,\"err\":\"encode\"}" dataUsingEncoding:NSUTF8StringEncoding];
    return data;
}

static NSString *ds3LANIP(void) {
    struct ifaddrs *ifa = NULL;
    NSString *best = nil;
    if (getifaddrs(&ifa) != 0) return @"";
    for (struct ifaddrs *p = ifa; p != NULL; p = p->ifa_next) {
        if (p->ifa_addr == NULL || p->ifa_addr->sa_family != AF_INET) continue;
        NSString *name = p->ifa_name ? [NSString stringWithUTF8String:p->ifa_name] : @"";
        if ([name isEqualToString:@"lo0"]) continue;
        char buf[INET_ADDRSTRLEN] = {0};
        struct sockaddr_in *sin = (struct sockaddr_in *)p->ifa_addr;
        if (!inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf))) continue;
        NSString *ip = [NSString stringWithUTF8String:buf];
        if (ip.length == 0) continue;
        if ([ip hasPrefix:@"127."] || [ip hasPrefix:@"169.254."]) continue;
        if ([name isEqualToString:@"en0"]) { best = ip; break; }   // Wi-Fi wins
        if (!best) best = ip;
    }
    freeifaddrs(ifa);
    return best ?: @"";
}

// ============================================================================
// DS3Link
// ============================================================================

static id ds3GameMainView(void) {
    Class cls = objc_getClass("bzGameMainView");
    if (!cls) return nil;
    SEL sel = sel_registerName("getSingleton");
    if (!class_getClassMethod(cls, sel)) return nil;
    return ((id (*)(id, SEL))objc_msgSend)((id)cls, sel);
}

@interface DS3FakeTouch : NSObject
@property (nonatomic, assign) CGPoint point;
@end

@implementation DS3FakeTouch
- (CGPoint)locationInView:(UIView *)view { return self.point; }
@end

/// Calls the game's real -[bzGameMainView touches*:withEvent:] methods. A tiny
/// stand-in touch answers -locationInView: with view-point coordinates.
static BOOL ds3SendTouchPhase(float x, float y, int phase) {
    id view = ds3GameMainView();
    if (!view) return NO;
    DS3FakeTouch *touch = [[DS3FakeTouch alloc] init];
    touch.point = CGPointMake(x, y);
    NSSet *touches = [NSSet setWithObject:touch];
    SEL sel = phase == 0 ? sel_registerName("touchesBegan:withEvent:")
            : phase == 1 ? sel_registerName("touchesMoved:withEvent:")
            : sel_registerName("touchesEnded:withEvent:");
    if (![view respondsToSelector:sel]) return NO;
    ((void (*)(id, SEL, id, id))objc_msgSend)(view, sel, touches, nil);
    return YES;
}

@interface DS3Link ()
- (NSDictionary *)handleTap:(NSDictionary *)req;
- (NSDictionary *)handleSwipe:(NSDictionary *)req;
@end

@implementation DS3Link

+ (instancetype)shared {
    static DS3Link *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ inst = [[DS3Link alloc] init]; });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        pthread_mutex_lock(&g_lock);
        if (g_token[0] == 0) {
            snprintf(g_token, sizeof(g_token), "%08x%08x", arc4random(), arc4random());
        }
        g_link.startedAt = time(NULL);
        pthread_mutex_unlock(&g_lock);
    }
    return self;
}

- (NSInteger)port { return g_link.port; }
- (NSString *)token { return [NSString stringWithUTF8String:g_token]; }

- (NSString *)statusLine {
    if (!g_link.running || g_link.port == 0) return @"LINK off";
    return [NSString stringWithFormat:@"LINK %ld tok=%s ip=%@",
            (long)g_link.port, g_token, ds3LANIP()];
}

// ---- lifecycle -------------------------------------------------------------

- (void)start {
    pthread_mutex_lock(&g_lock);
    if (g_link.running) { pthread_mutex_unlock(&g_lock); return; }

    int fd = ::socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        pthread_mutex_unlock(&g_lock);
        CW3LogErr(@"LINK", @"socket() failed: %s", strerror(errno));
        return;
    }
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));

    BOOL bound = NO;
    for (int i = 0; i < kLinkPortTries; i++) {
        struct sockaddr_in addr;
        memset(&addr, 0, sizeof(addr));
        addr.sin_family = AF_INET;
        addr.sin_port = htons((uint16_t)(kLinkFirstPort + i));
        addr.sin_addr.s_addr = htonl(INADDR_ANY);
        if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0) {
            g_link.port = kLinkFirstPort + i;
            bound = YES;
            break;
        }
    }
    if (!bound) {
        char msg[128];
        snprintf(msg, sizeof(msg), "bind %d..%d failed: %s", kLinkFirstPort,
                 kLinkFirstPort + kLinkPortTries - 1, strerror(errno));
        ::close(fd);
        pthread_mutex_unlock(&g_lock);
        CW3LogErr(@"LINK", @"%s", msg);
        return;
    }
    if (listen(fd, 8) != 0) {
        ::close(fd);
        pthread_mutex_unlock(&g_lock);
        CW3LogErr(@"LINK", @"listen failed: %s", strerror(errno));
        return;
    }
    int flags = fcntl(fd, F_GETFL);
    if (flags >= 0) fcntl(fd, F_SETFL, flags | O_NONBLOCK);

    g_link.listenFD = fd;
    g_link.running = 1;
    NSInteger port = g_link.port;
    pthread_mutex_unlock(&g_lock);

    CW3LogInfo(@"LINK", @"%@ (UDP beacon :%u every 3s)", [self statusLine], (unsigned)kBeaconPort);

    pthread_t srv, beacon;
    if (pthread_create(&srv, NULL, ds3ServerThread, NULL) == 0) pthread_detach(srv);
    else CW3LogErr(@"LINK", @"server thread failed to start");

    if (pthread_create(&beacon, NULL, ds3BeaconThread, NULL) == 0) pthread_detach(beacon);
    else CW3LogWarn(@"LINK", @"beacon thread failed to start (server still on %ld)", (long)port);
}

- (void)stop {
    pthread_mutex_lock(&g_lock);
    g_link.running = 0;
    if (g_link.listenFD >= 0) { ::close(g_link.listenFD); g_link.listenFD = -1; }
    pthread_mutex_unlock(&g_lock);
    CW3LogInfo(@"LINK", @"listener stopped");
}

// ---- worker threads --------------------------------------------------------

static void *ds3ServerThread(void *ctx) {
    (void)ctx;
    DS3Link *link = [DS3Link shared];
    while (g_link.running) {
        struct sockaddr_in peer;
        socklen_t peerLen = sizeof(peer);
        int cfd = accept(g_link.listenFD, (struct sockaddr *)&peer, &peerLen);
        if (cfd < 0) {
            if (!g_link.running) break;
            usleep(20 * 1000);
            continue;
        }
        struct timeval tv;
        tv.tv_sec = 10;
        tv.tv_usec = 0;
        setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        setsockopt(cfd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
        int noSigPipe = 1;
        setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, sizeof(noSigPipe));
        int noDelay = 1;
        setsockopt(cfd, IPPROTO_TCP, TCP_NODELAY, &noDelay, sizeof(noDelay));
        // Accepted sockets may inherit O_NONBLOCK; large /shot replies would abort at EAGAIN.
        int fl = fcntl(cfd, F_GETFL);
        if (fl >= 0) fcntl(cfd, F_SETFL, fl & ~O_NONBLOCK);
        @autoreleasepool { [link serveConnection:cfd]; }
        ::close(cfd);
    }
    return NULL;
}

static void *ds3BeaconThread(void *ctx) {
    (void)ctx;
    int s = ::socket(AF_INET, SOCK_DGRAM, 0);
    if (s < 0) return NULL;
    int on = 1;
    setsockopt(s, SOL_SOCKET, SO_BROADCAST, &on, sizeof(on));

    while (g_link.running) {
        @autoreleasepool {
            NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
            NSString *payload = [NSString stringWithFormat:@"CW3LINK1 %ld %s %@ ios%@ %@",
                                 (long)g_link.port, g_token, ds3LANIP(),
                                 [[UIDevice currentDevice] systemVersion],
                                 info[@"CFBundleIdentifier"] ?: @"?"];
            NSData *data = [payload dataUsingEncoding:NSUTF8StringEncoding];
            struct sockaddr_in addr;
            memset(&addr, 0, sizeof(addr));
            addr.sin_family = AF_INET;
            addr.sin_port = htons(kBeaconPort);
            addr.sin_addr.s_addr = htonl(INADDR_BROADCAST);
            sendto(s, data.bytes, data.length, 0, (struct sockaddr *)&addr, sizeof(addr));

            // Some APs drop 255.255.255.255 but forward the directed broadcast.
            NSArray<NSString *> *parts = [ds3LANIP() componentsSeparatedByString:@"."];
            if (parts.count == 4) {
                NSString *directed = [NSString stringWithFormat:@"%@.%@.%@.255",
                                      parts[0], parts[1], parts[2]];
                addr.sin_addr.s_addr = inet_addr(directed.UTF8String);
                sendto(s, data.bytes, data.length, 0, (struct sockaddr *)&addr, sizeof(addr));
            }
        }
        for (int i = 0; i < 30 && g_link.running; i++) usleep(100 * 1000);
    }
    ::close(s);
    return NULL;
}

// ---- HTTP ------------------------------------------------------------------

- (void)serveConnection:(int)fd {
    uint8_t *req = (uint8_t *)malloc(kMaxRequestBytes);
    if (!req) return;

    size_t headerLen = 0;
    size_t used = 0;
    while (used < kMaxRequestBytes - 1) {
        ssize_t n = recv(fd, req + used, kMaxRequestBytes - 1 - used, 0);
        if (n <= 0) { free(req); return; }
        used += (size_t)n;
        req[used] = 0;
        char *end = strstr((char *)req, "\r\n\r\n");
        if (end) { headerLen = (size_t)(end - (char *)req) + 4; break; }
    }
    if (headerLen == 0) {
        [self reply:fd status:400 type:@"application/json"
               body:ds3JSON(@{ @"ok": @NO, @"err": @"headers too large" })];
        free(req);
        return;
    }

    char method[8] = {0};
    char path[1024] = {0};
    char *lineEnd = strstr((char *)req, "\r\n");
    char *headerStart = (char *)req + headerLen;
    if (lineEnd) {
        // Headers begin right after the request line's CRLF. Capture the offset
        // before the line is split, otherwise the first header is skipped.
        headerStart = lineEnd + 2;
        *lineEnd = 0;
        char *sp1 = strchr((char *)req, ' ');
        if (sp1) {
            *sp1 = 0;
            strlcpy(method, (char *)req, sizeof(method));
            char *sp2 = strchr(sp1 + 1, ' ');
            if (sp2) {
                *sp2 = 0;
                strlcpy(path, sp1 + 1, sizeof(path));
            }
        }
        *lineEnd = '\r';
    }

    size_t contentLength = 0;
    char token[64] = {0};
    const char *cursor = headerStart;
    const char *reqEnd = (const char *)req + headerLen;
    while (cursor < reqEnd) {
        const char *eol = strstr(cursor, "\r\n");
        if (!eol || eol == cursor) break;
        if (strncasecmp(cursor, "content-length:", 15) == 0) {
            contentLength = (size_t)strtoul(cursor + 15, NULL, 10);
        } else if (strncasecmp(cursor, "x-cw3-token:", 12) == 0) {
            const char *v = cursor + 12;
            while (*v == ' ') v++;
            size_t n = (size_t)(eol - v);
            if (n >= sizeof(token)) n = sizeof(token) - 1;
            memcpy(token, v, n);
            token[n] = 0;
        }
        cursor = eol + 2;
    }

    if (contentLength > kMaxRequestBytes) {
        [self reply:fd status:400 type:@"application/json"
               body:ds3JSON(@{ @"ok": @NO, @"err": @"body too large" })];
        free(req);
        return;
    }

    NSData *reqBody = [NSData data];
    if (contentLength > 0) {
        size_t have = used > headerLen ? used - headerLen : 0;
        if (have > contentLength) have = contentLength;
        NSMutableData *acc = [NSMutableData dataWithBytes:req + headerLen length:have];
        while (acc.length < contentLength) {
            uint8_t tmp[8192];
            size_t want = contentLength - acc.length;
            if (want > sizeof(tmp)) want = sizeof(tmp);
            ssize_t n = recv(fd, tmp, want, 0);
            if (n <= 0) break;
            [acc appendBytes:tmp length:(NSUInteger)n];
        }
        reqBody = acc;
    }
    free(req);

    g_link.requests++;

    if (strcmp(token, g_token) != 0) {
        [self reply:fd status:401 type:@"application/json"
               body:ds3JSON(@{ @"ok": @NO, @"err": @"bad token",
                               @"hint": @"the token is on the LINK line in the CW3Client log" })];
        return;
    }

    int status = 200;
    NSString *ctype = @"application/json";
    NSData *body = nil;
    @try {
        body = [self route:method path:path body:reqBody status:&status type:&ctype];
    } @catch (NSException *ex) {
        status = 500;
        ctype = @"application/json";
        body = ds3JSON(@{ @"ok": @NO, @"err": [NSString stringWithFormat:@"%@: %@",
                                                 ex.name ?: @"exception", ex.reason ?: @"?"] });
    }
    if (!body) {
        status = 404;
        ctype = @"application/json";
        body = ds3JSON(@{ @"ok": @NO, @"err": @"no such route" });
    }
    [self reply:fd status:status type:ctype body:body];
}

- (void)reply:(int)fd status:(int)status type:(NSString *)type body:(NSData *)body {
    const char *reason = status == 200 ? "OK"
                       : status == 400 ? "Bad Request"
                       : status == 401 ? "Unauthorized"
                       : status == 404 ? "Not Found"
                       : "Error";
    NSString *head = [NSString stringWithFormat:
        @"HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %lu\r\n"
         "Connection: close\r\nCache-Control: no-store\r\n\r\n",
        status, reason, type.UTF8String, (unsigned long)body.length];
    ds3SendAll(fd, head.UTF8String, strlen(head.UTF8String));
    if (body.length > 0) ds3SendAll(fd, body.bytes, body.length);
}

// ---- routing ---------------------------------------------------------------

- (NSData *)route:(const char *)method path:(const char *)rawPath
             body:(NSData *)rawBody status:(int *)status type:(NSString **)type {
    NSString *full = [NSString stringWithUTF8String:rawPath ?: "/"];
    NSString *path = full;
    NSString *query = @"";
    NSRange qm = [full rangeOfString:@"?"];
    if (qm.location != NSNotFound) {
        path = [full substringToIndex:qm.location];
        query = [full substringFromIndex:qm.location + 1];
    }
    BOOL isGet = (strcmp(method, "GET") == 0);

    if ([path isEqualToString:@"/info"]) {
        return ds3JSON(@{ @"ok": @YES, @"port": @(g_link.port), @"ip": ds3LANIP(),
                          @"pid": @(getpid()), @"uptime": @((long long)(time(NULL) - g_link.startedAt)),
                          @"requests": @(g_link.requests),
                          @"slide": @(CW3Offsets::getImageSlide()),
                          @"imagebase": @(CW3Offsets::getImageSlide() + 0x100000000ULL),
                          @"ios": [[UIDevice currentDevice] systemVersion],
                          @"model": [[UIDevice currentDevice] model] });
    }

    if ([path isEqualToString:@"/state"]) return ds3JSON([self stateDict]);

    if ([path isEqualToString:@"/hooks"]) {
        return ds3JSON(@{ @"ok": @YES, @"hooks": [[CW3Logger shared] hookStatuses] });
    }

    if ([path isEqualToString:@"/log"]) {
        NSUInteger since = 0;
        NSUInteger max = 400;
        for (NSString *kv in [query componentsSeparatedByString:@"&"]) {
            NSArray<NSString *> *p = [kv componentsSeparatedByString:@"="];
            if (p.count != 2) continue;
            if ([p[0] isEqualToString:@"since"]) since = (NSUInteger)[p[1] integerValue];
            else if ([p[0] isEqualToString:@"max"]) max = (NSUInteger)[p[1] integerValue];
        }
        if (max == 0 || max > 5000) max = 5000;
        NSUInteger next = since;
        BOOL dropped = NO;
        NSArray<NSString *> *lines = [[CW3Logger shared] linesSince:since next:&next dropped:&dropped];
        if (lines.count > max) {
            lines = [lines subarrayWithRange:NSMakeRange(lines.count - max, max)];
            dropped = YES;
        }
        return ds3JSON(@{ @"ok": @YES, @"lines": lines, @"next": @(next), @"dropped": @(dropped) });
    }

    if ([path isEqualToString:@"/shot"]) {
        NSData *png = [self screenshotPNG];
        if (!png) {
            *status = 404;
            return ds3JSON(@{ @"ok": @NO, @"err": @"no window to capture (GL views often render black)" });
        }
        *type = @"image/png";
        return png;
    }

    if ([path isEqualToString:@"/mem"] && !isGet) return ds3JSON([self handleMem:rawBody]);
    if ([path isEqualToString:@"/act"] && !isGet) return ds3JSON([self handleAct:rawBody]);
    if ([path isEqualToString:@"/cfg"] && !isGet) return ds3JSON([self handleCfg:rawBody]);
    if ([path isEqualToString:@"/enc"] && !isGet) return ds3JSON([self handleEnc:rawBody]);
    if ([path isEqualToString:@"/tap"] && !isGet) {
        id obj = rawBody.length ? [NSJSONSerialization JSONObjectWithData:rawBody options:0 error:nil] : nil;
        if (![obj isKindOfClass:[NSDictionary class]])
            return ds3JSON(@{ @"ok": @NO, @"err": @"body must be a JSON object" });
        return ds3JSON([self handleTap:(NSDictionary *)obj]);
    }
    if ([path isEqualToString:@"/swipe"] && !isGet) {
        id obj = rawBody.length ? [NSJSONSerialization JSONObjectWithData:rawBody options:0 error:nil] : nil;
        if (![obj isKindOfClass:[NSDictionary class]])
            return ds3JSON(@{ @"ok": @NO, @"err": @"body must be a JSON object" });
        return ds3JSON([self handleSwipe:(NSDictionary *)obj]);
    }

    return nil;
}

// ---- route: state ----------------------------------------------------------

- (NSDictionary *)stateDict {
    CW3RuntimeSnapshot snap = [[CW3Hooks shared] snapshot];
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"ok"] = @YES;
    d[@"gs"] = [NSString stringWithFormat:@"0x%lx", (unsigned long)snap.gameStatePtr];
    d[@"scene"] = @(snap.sceneId);
    d[@"mode"] = @(snap.battleMode);
    d[@"inBattle"] = @(snap.inBattle);
    d[@"allies"] = @(snap.activeAllies);
    d[@"enemies"] = @(snap.activeEnemies);
    d[@"gold"] = @(snap.battleGold);
    d[@"score"] = @(snap.battleScore);
    d[@"towerFloor"] = @(snap.towerFloor);
    d[@"drops"] = @[@(snap.battleDrops[0]), @(snap.battleDrops[1]), @(snap.battleDrops[2]),
                    @(snap.battleDrops[3]), @(snap.battleDrops[4])];
    d[@"ticks"] = @((unsigned long long)snap.tickCount);

    NSDictionary *caps = [[DS3Config shared] stageCaps];
    if (caps.count) d[@"stageCaps"] = caps;

    if (snap.gameStatePtr) {
        uintptr_t gs = snap.gameStatePtr;
        d[@"adventureBonus"] = @([[CW3Hooks shared] ds3ReadAdventureBonus]);
        d[@"adventureEarned"] = @([[CW3Hooks shared] ds3ReadAdventureEarned]);
        uint8_t wallet[0x80];
        if (ds3ReadMem(gs + 0x150D80, wallet, sizeof(wallet))) {
            d[@"walletRaw"] = ds3HexString(wallet, sizeof(wallet));
        }
        int32_t wg = 0, wgr = 0, wp = 0;
        if ([[CW3Hooks shared] ds3ReadWalletGold:&wg green:&wgr purple:&wp]) {
            d[@"walletGold"] = @(wg);
            d[@"walletGreen"] = @(wgr);
            d[@"walletPurple"] = @(wp);
        }
        int32_t wpm = 0, wpc = 0;
        if ([[CW3Hooks shared] ds3ReadPaidWalletMoney:&wpm crystal:&wpc]) {
            d[@"walletPaidGold"] = @(wpm);
            d[@"walletPaidCrystal"] = @(wpc);
        }
        int32_t de = 0, dn = 0, dh = 0, dq = 0, dc = 0;
        if ([[CW3Hooks shared] ds3ReadDailyPointsEasy:&de normal:&dn hard:&dh quest:&dq challenge:&dc]) {
            d[@"dailyEasy"] = @(de);
            d[@"dailyNormal"] = @(dn);
            d[@"dailyHard"] = @(dh);
            d[@"questPoint"] = @(dq);
            d[@"challengePoint"] = @(dc);
        }
    }
    return d;
}

// ---- route: memory ---------------------------------------------------------

- (NSDictionary *)handleMem:(NSData *)rawBody {
    id obj = rawBody.length ? [NSJSONSerialization JSONObjectWithData:rawBody options:0 error:nil] : nil;
    if (![obj isKindOfClass:[NSDictionary class]]) return @{ @"ok": @NO, @"err": @"body must be a JSON object" };
    NSDictionary *req = obj;

    NSString *op = [req[@"op"] isKindOfClass:[NSString class]] ? req[@"op"] : @"read";
    uintptr_t addr = 0;
    BOOL haveAddr = NO;
    if (req[@"addr"] != nil) haveAddr = ds3ParseU64(req[@"addr"], &addr);
    if (!haveAddr && req[@"rva"] != nil) {
        uintptr_t rva = 0;
        if (!ds3ParseU64(req[@"rva"], &rva)) return @{ @"ok": @NO, @"err": @"bad rva (hex string expected)" };
        addr = CW3Offsets::resolveAddress(rva);
        haveAddr = YES;
    }
    if (!haveAddr) return @{ @"ok": @NO, @"err": @"need addr or rva" };

    NSString *addrStr = [NSString stringWithFormat:@"0x%lx", (unsigned long)addr];

    if ([op isEqualToString:@"read"]) {
        uintptr_t size = 16;
        if (req[@"size"] != nil && !ds3ParseU64(req[@"size"], &size)) {
            return @{ @"ok": @NO, @"err": @"bad size" };
        }
        if (size == 0 || size > kMaxReadBytes) return @{ @"ok": @NO, @"err": @"size out of range" };
        NSMutableData *buf = [NSMutableData dataWithLength:(NSUInteger)size];
        if (!ds3ReadMem(addr, buf.mutableBytes, (size_t)size)) {
            return @{ @"ok": @NO, @"err": @"unreadable", @"addr": addrStr };
        }
        int64_t asInt = 0;
        if (size >= 8) memcpy(&asInt, buf.bytes, 8);
        else if (size >= 4) { int32_t v = 0; memcpy(&v, buf.bytes, 4); asInt = v; }
        return @{ @"ok": @YES, @"addr": addrStr, @"size": @(size),
                  @"hex": ds3HexString(buf.bytes, (size_t)size), @"int": @(asInt) };
    }

    if ([op isEqualToString:@"write"]) {
        NSData *payload = nil;
        if ([req[@"hex"] isKindOfClass:[NSString class]]) {
            payload = ds3DataFromHex(req[@"hex"]);
        } else if (req[@"int"] != nil) {
            int64_t v = [req[@"int"] longLongValue];
            size_t size = 8;
            uintptr_t want = 0;
            if (req[@"size"] != nil) {
                if (!ds3ParseU64(req[@"size"], &want) || want == 0 || want > 8) {
                    return @{ @"ok": @NO, @"err": @"size must be 1..8" };
                }
                size = (size_t)want;
            }
            payload = [NSData dataWithBytes:&v length:size];
        }
        if (payload.length == 0) return @{ @"ok": @NO, @"err": @"need hex or int" };
        if (payload.length > kMaxReadBytes) return @{ @"ok": @NO, @"err": @"payload too large" };
        BOOL ok = ds3WriteMem(addr, payload.bytes, payload.length);
        NSMutableDictionary *r = [NSMutableDictionary dictionary];
        r[@"ok"] = @(ok);
        r[@"addr"] = addrStr;
        r[@"size"] = @(payload.length);
        if (!ok) r[@"err"] = @"write failed (unmapped or read-only page)";
        return r;
    }

    return @{ @"ok": @NO, @"err": @"op must be read or write" };
}

// ---- route: actions --------------------------------------------------------

- (NSDictionary *)handleAct:(NSData *)rawBody {
    id obj = rawBody.length ? [NSJSONSerialization JSONObjectWithData:rawBody options:0 error:nil] : nil;
    NSDictionary *req = [obj isKindOfClass:[NSDictionary class]] ? obj : @{};
    NSString *name = [req[@"name"] isKindOfClass:[NSString class]] ? req[@"name"] : @"";
    int64_t arg = [req[@"arg"] respondsToSelector:@selector(longLongValue)]
                ? [req[@"arg"] longLongValue] : 0;
    DS3Exploits *ex = [DS3Exploits shared];
    CW3Hooks *hk = [CW3Hooks shared];
    __block NSString *result = @"";

    if ([name isEqualToString:@"instantWin"]) {
        ds3OnMain(^{ [ex instantWin]; });
        result = @"instantWin";
    } else if ([name isEqualToString:@"healAllies"]) {
        ds3OnMain(^{ [ex healAllies]; });
        result = @"healAllies";
    } else if ([name isEqualToString:@"pushEnemiesBack"]) {
        ds3OnMain(^{ [ex pushEnemiesBack]; });
        result = @"pushEnemiesBack";
    } else if ([name isEqualToString:@"pullEnemiesFront"]) {
        ds3OnMain(^{ [ex pullEnemiesFront]; });
        result = @"pullEnemiesFront";
    } else if ([name isEqualToString:@"injectDrops"]) {
        ds3OnMain(^{ result = [ex injectDropsNow] ?: @""; });
    } else if ([name isEqualToString:@"injectGold"]) {
        ds3OnMain(^{ result = [ex injectGoldNow:arg] ?: @""; });
    } else if ([name isEqualToString:@"applyScore"]) {
        __block BOOL ok = NO;
        ds3OnMain(^{ ok = [ex applyScoreNow]; });
        result = ok ? @"score applied" : @"score rejected (mode/stage)";
    } else if ([name isEqualToString:@"applyRaidScore"]) {
        __block BOOL ok = NO;
        ds3OnMain(^{ ok = [ex applyRaidScoreNow]; });
        result = ok ? @"raid score applied" : @"raid score rejected (GS unavailable)";
    } else if ([name isEqualToString:@"applyTeamBattleScore"]) {
        __block BOOL ok = NO;
        ds3OnMain(^{ ok = [ex applyTeamBattleScoreNow]; });
        result = ok ? @"team battle score applied" : @"team battle score rejected (GS unavailable)";
    } else if ([name isEqualToString:@"applyGunnerScore"]) {
        __block BOOL ok = NO;
        ds3OnMain(^{ ok = [ex applyGunnerScoreNow]; });
        result = ok ? @"gunner score applied" : @"gunner score rejected (needs Gunner mode)";
    } else if ([name isEqualToString:@"applyGunnerKills"]) {
        __block BOOL ok = NO;
        ds3OnMain(^{ ok = [ex applyGunnerKillsNow]; });
        result = ok ? @"gunner kills applied" : @"gunner kills rejected (needs Mode 33)";
    } else if ([name isEqualToString:@"applyTowerFloor"]) {
        __block BOOL ok = NO;
        ds3OnMain(^{ ok = [ex applyTowerFloorNow]; });
        result = ok ? @"tower floor applied" : @"tower floor rejected (needs Mode 131/132)";
    } else if ([name isEqualToString:@"applyRaidSeq"]) {
        __block BOOL ok = NO;
        ds3OnMain(^{ ok = [ex applyRaidSeqNow]; });
        result = ok ? @"raid stg_seq applied" : @"raid stg_seq rejected (needs Mode 104 / int32)";
    } else if ([name isEqualToString:@"mailSpam"]) {
        NSInteger n = (NSInteger)(arg > 0 ? arg : 3);
        __block NSString *r = @"";
        ds3OnMain(^{
            if ([ex hasMailPayload]) {
                [ex mailSpam:n];
                r = [NSString stringWithFormat:@"mailSpam x%ld", (long)n];
            } else {
                r = @"mailSpam: chưa bắt được cmd 86 — claim 1 mail trước";
            }
        });
        result = r;
    } else if ([name isEqualToString:@"unlockAllStars"]) {
        __block int n = 0;
        ds3OnMain(^{ n = [ex unlockAllStars]; });
        result = [NSString stringWithFormat:@"stars unlocked: %d", n];
    } else if ([name isEqualToString:@"softenWinMap"]) {
        __block int n = 0;
        ds3OnMain(^{ n = [ex softenWinMap]; });
        result = [NSString stringWithFormat:@"castle softened: %d", n];
    } else if ([name isEqualToString:@"applyWalletBypassNow"]) {
        ds3OnMain(^{ result = [ex applyWalletBypassNow] ?: @""; });
    } else if ([name isEqualToString:@"applyDailyBypassNow"]) {
        ds3OnMain(^{ result = [ex applyDailyBypassNow] ?: @""; });
    } else if ([name isEqualToString:@"claimLobby306"]) {
        ds3OnMain(^{ result = [ex probeCmd306] ?: @""; });
    } else if ([name isEqualToString:@"probe216"]) {
        ds3OnMain(^{ result = [ex probeCmd216Row:arg] ?: @""; });
    } else if ([name isEqualToString:@"bypassAllNow"]) {
        ds3OnMain(^{ [ex enableBypassPreset]; });
        result = @"bypass preset applied";
    } else if ([name isEqualToString:@"bypassOff"]) {
        ds3OnMain(^{ [ex disableBypass]; });
        result = @"bypass off";
    } else if ([name isEqualToString:@"replayPacket"]) {
        __block BOOL ok = NO;
        ds3OnMain(^{ ok = [ex replayCapturedPacket]; });
        result = ok ? @"packet replayed" : @"no captured packet";
    } else if ([name isEqualToString:@"spamWin"]) {
        NSInteger n = (NSInteger)(arg > 0 ? arg : 3);
        ds3OnMain(^{ [ex spamWin:n]; });
        result = [NSString stringWithFormat:@"spamWin x%ld", (long)n];
    } else if ([name isEqualToString:@"applyOnce"]) {
        ds3OnMain(^{ [ex applyOnce]; });
        result = @"applyOnce";
    } else if ([name isEqualToString:@"setBattleGold"]) {
        __block NSString *r = @"";
        ds3OnMain(^{ r = [hk injectBattleGold:arg] ?: @""; });
        result = r;
    } else if ([name isEqualToString:@"instantWinBattle"]) {
        ds3OnMain(^{ [hk instantWinBattle]; });
        result = @"instantWinBattle";
    } else if ([name isEqualToString:@"macroLearn"]) {
        ds3OnMain(^{ [[DS3Macro shared] startLearning:(NSInteger)arg]; });
        result = [NSString stringWithFormat:@"learning slot %lld", (long long)arg];
    } else if ([name isEqualToString:@"macroStop"]) {
        ds3OnMain(^{ [[DS3Macro shared] stopLearning]; });
        result = [[DS3Macro shared] statusLine];
    } else if ([name isEqualToString:@"macroLoop"]) {
        ds3OnMain(^{ [[DS3Macro shared] setLoopOn:(arg != 0)]; });
        result = [[DS3Macro shared] statusLine];
    } else if ([name isEqualToString:@"macroReplay"]) {
        __block NSInteger sent = 0;
        ds3OnMain(^{ sent = [[DS3Macro shared] replaySlot:(NSInteger)arg]; });
        result = [NSString stringWithFormat:@"replayed %ld frame(s)", (long)sent];
    } else if ([name isEqualToString:@"macroClear"]) {
        ds3OnMain(^{ [[DS3Macro shared] clearSlot:(NSInteger)arg]; });
        result = [NSString stringWithFormat:@"cleared slot %lld", (long long)arg];
    } else if ([name isEqualToString:@"macroStatus"]) {
        result = [[[DS3Macro shared] summary] componentsJoinedByString:@" | "];
    } else {
        return @{ @"ok": @NO, @"err": @"unknown action",
                  @"known": @[ @"instantWin", @"healAllies", @"pushEnemiesBack", @"pullEnemiesFront",
                               @"injectDrops", @"injectGold", @"applyScore", @"applyWalletBypassNow",
                               @"applyDailyBypassNow", @"claimLobby306", @"probe216", @"bypassAllNow", @"bypassOff", @"replayPacket",
                               @"spamWin", @"applyOnce", @"setBattleGold", @"instantWinBattle",
                               @"applyGunnerKills", @"applyTowerFloor", @"applyRaidSeq", @"mailSpam",
                               @"unlockAllStars", @"softenWinMap",
                               @"macroLearn", @"macroStop", @"macroLoop", @"macroReplay",
                               @"macroClear", @"macroStatus" ] };
    }
    return @{ @"ok": @YES, @"action": name, @"result": result ?: @"" };
}

// ---- route: config ---------------------------------------------------------

- (NSDictionary *)handleCfg:(NSData *)rawBody {
    id obj = rawBody.length ? [NSJSONSerialization JSONObjectWithData:rawBody options:0 error:nil] : nil;
    if (![obj isKindOfClass:[NSDictionary class]]) return @{ @"ok": @NO, @"err": @"body must be a JSON object" };
    NSDictionary *req = obj;
    NSString *key = [req[@"key"] isKindOfClass:[NSString class]] ? req[@"key"] : @"";
    if (key.length == 0) return @{ @"ok": @NO, @"err": @"need key" };

    DS3Config *cfg = [DS3Config shared];
    __block NSDictionary *out = nil;
    ds3OnMain(^{
        NSString *err = nil;
        if ([cfg setFieldValue:req[@"value"] forKey:key error:&err]) {
            [cfg save];
            id actual = [cfg valueForKey:key];
            out = @{ @"ok": @YES, @"key": key, @"value": actual ?: [NSNull null] };
        } else {
            out = @{ @"ok": @NO, @"err": err ?: @"set failed" };
        }
    });
    return out ?: @{ @"ok": @NO, @"err": @"config write failed" };
}

// ---- route: encrypted value probe -----------------------------------------

- (NSDictionary *)handleEnc:(NSData *)rawBody {
    id obj = rawBody.length ? [NSJSONSerialization JSONObjectWithData:rawBody options:0 error:nil] : nil;
    if (![obj isKindOfClass:[NSDictionary class]]) return @{ @"ok": @NO, @"err": @"body must be a JSON object" };
    NSDictionary *req = obj;

    uintptr_t addr = 0;
    if (!ds3ParseU64(req[@"addr"], &addr)) {
        return @{ @"ok": @NO, @"err": @"need addr (absolute address, hex string)" };
    }
    uintptr_t vtOff = 16;
    uintptr_t wide = 0;
    if (req[@"vt"] != nil && !ds3ParseU64(req[@"vt"], &vtOff)) return @{ @"ok": @NO, @"err": @"bad vt" };
    if (req[@"wide"] != nil && !ds3ParseU64(req[@"wide"], &wide)) return @{ @"ok": @NO, @"err": @"bad wide" };

    uintptr_t vt = 0, fn = 0;
    if (!ds3ReadMem(addr, &vt, sizeof(vt)) || vt < 0x100000000ULL) {
        return @{ @"ok": @NO, @"err": @"no vtable at addr" };
    }
    if (!ds3ReadMem(vt + vtOff, &fn, sizeof(fn)) || fn < 0x100000000ULL) {
        return @{ @"ok": @NO, @"err": @"no getter at that vtable slot" };
    }
    int64_t value = 0;
    @try {
        if (wide) {
            typedef int64_t (*Fn)(void *);
            value = ((Fn)fn)((void *)addr);
        } else {
            typedef int32_t (*Fn)(void *);
            value = (int64_t)((Fn)fn)((void *)addr);
        }
    } @catch (NSException *ignored) {
        return @{ @"ok": @NO, @"err": @"getter threw" };
    }
    return @{ @"ok": @YES,
              @"addr": [NSString stringWithFormat:@"0x%lx", (unsigned long)addr],
              @"vt": [NSString stringWithFormat:@"0x%lx", (unsigned long)vt],
              @"fn": [NSString stringWithFormat:@"0x%lx", (unsigned long)fn],
              @"value": @(value) };
}

// ---- synthetic input -------------------------------------------------------

- (NSDictionary *)handleTap:(NSDictionary *)req {
    double x = [req[@"x"] doubleValue];
    double y = [req[@"y"] doubleValue];
    if (x < 0 || y < 0 || x > 4096 || y > 4096)
        return @{ @"ok": @NO, @"err": @"x/y out of range (0..4096)" };
    double holdMs = req[@"holdMs"] ? [req[@"holdMs"] doubleValue] : 60.0;
    holdMs = MAX(20.0, MIN(2000.0, holdMs));
    __block BOOL sent = NO;
    ds3OnMain(^{ sent = ds3SendTouchPhase((float)x, (float)y, 0); });
    if (!sent) return @{ @"ok": @NO, @"err": @"game main view/stateManager unavailable" };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(holdMs * 0.4 * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        ds3SendTouchPhase((float)x, (float)y, 1);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(holdMs * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        ds3SendTouchPhase((float)x, (float)y, 2);
    });
    return @{ @"ok": @YES, @"tap": @[@(x), @(y)], @"holdMs": @(holdMs) };
}

- (NSDictionary *)handleSwipe:(NSDictionary *)req {
    double x1 = [req[@"x1"] doubleValue], y1 = [req[@"y1"] doubleValue];
    double x2 = [req[@"x2"] doubleValue], y2 = [req[@"y2"] doubleValue];
    if (x1 < 0 || y1 < 0 || x2 < 0 || y2 < 0 || x1 > 4096 || y1 > 4096 || x2 > 4096 || y2 > 4096)
        return @{ @"ok": @NO, @"err": @"coordinates out of range (0..4096)" };
    double ms = req[@"ms"] ? [req[@"ms"] doubleValue] : 500.0;
    ms = MAX(80.0, MIN(3000.0, ms));
    __block BOOL sent = NO;
    ds3OnMain(^{ sent = ds3SendTouchPhase((float)x1, (float)y1, 0); });
    if (!sent) return @{ @"ok": @NO, @"err": @"game main view/stateManager unavailable" };
    const int steps = 16;
    for (int i = 1; i <= steps; i++) {
        double t = (double)i / (double)steps;
        float x = (float)(x1 + (x2 - x1) * t);
        float y = (float)(y1 + (y2 - y1) * t);
        int phase = (i == steps) ? 2 : 1;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(ms * t * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{ ds3SendTouchPhase(x, y, phase); });
    }
    return @{ @"ok": @YES, @"swipe": @[@(x1), @(y1), @(x2), @(y2)], @"ms": @(ms) };
}

// ---- route: screenshot -----------------------------------------------------

- (NSData *)screenshotPNG {
    __block NSData *png = nil;
    ds3OnMain(^{
        UIWindow *win = nil;
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (!w.hidden) { win = w; break; }
        }
        if (!win) win = [UIApplication sharedApplication].keyWindow;
        if (!win || win.bounds.size.width < 1.0) return;
        UIGraphicsBeginImageContextWithOptions(win.bounds.size, NO, 0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        if (!ctx) { UIGraphicsEndImageContext(); return; }
        BOOL ok = NO;
        @try { ok = [win drawViewHierarchyInRect:win.bounds afterScreenUpdates:NO]; }
        @catch (NSException *ignored) { ok = NO; }
        if (!ok) {
            @try { [win.layer renderInContext:ctx]; } @catch (NSException *ignored) {}
        }
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        if (img) png = UIImagePNGRepresentation(img);
    });
    return png;
}

@end
