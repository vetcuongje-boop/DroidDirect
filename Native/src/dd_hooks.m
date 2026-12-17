#import "dd_common.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static const NSUInteger kDDMaxLogChars = 256 * 1024;
static dispatch_queue_t gLogQueue = nil;
static NSMutableString *gLogBuffer = nil;
static BOOL gNotifyScheduled = NO;
static int gLogFileFd = -1;
static BOOL gRedirectActive = NO;

static void DDInitLogQueue(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gLogQueue = dispatch_queue_create("vn.starling.droiddirect.log", DISPATCH_QUEUE_SERIAL);
        gLogBuffer = [NSMutableString stringWithCapacity:32768];
    });
}

NSString *DDRedactSensitiveText(NSString *text) {
    if (!text.length) return @"";
    static NSRegularExpression *reSession = nil;
    static NSRegularExpression *reArg = nil;
    static NSRegularExpression *reJson = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        reSession = [NSRegularExpression regularExpressionWithPattern:@"\\(Session ID is [^\\)]+\\)"
                                                              options:0 error:nil];
        reArg = [NSRegularExpression regularExpressionWithPattern:@"(--accessToken\\s+)(\\S+)"
                                                          options:0 error:nil];
        reJson = [NSRegularExpression regularExpressionWithPattern:@"(\"access_?[Tt]oken\"\\s*:\\s*\")([^\"]+)(\")"
                                                           options:0 error:nil];
    });
    NSMutableString *m = [text mutableCopy];
    [reSession replaceMatchesInString:m options:0 range:NSMakeRange(0, m.length) withTemplate:@"(Session ID is <REDACTED>)"];
    [reArg replaceMatchesInString:m options:0 range:NSMakeRange(0, m.length) withTemplate:@"$1<REDACTED>"];
    [reJson replaceMatchesInString:m options:0 range:NSMakeRange(0, m.length) withTemplate:@"$1<REDACTED>$3"];
    return m;
}

static void DDScheduleLogNotificationLocked(void) {
    if (gNotifyScheduled) return;
    gNotifyScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(150 * NSEC_PER_MSEC)), gLogQueue, ^{
        gNotifyScheduled = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:DDLogUpdatedNotification object:nil];
        });
    });
}

void DDAppendLogText(NSString *text) {
    if (!text.length) return;
    DDInitLogQueue();
    NSString *clean = DDRedactSensitiveText(text);
    dispatch_async(gLogQueue, ^{
        if (gLogFileFd >= 0) {
            const char *utf8 = clean.UTF8String;
            if (utf8) {
                size_t len = strlen(utf8);
                size_t off = 0;
                while (off < len) {
                    ssize_t w = write(gLogFileFd, utf8 + off, len - off);
                    if (w <= 0) break;
                    off += (size_t)w;
                }
            }
        }
        [gLogBuffer appendString:clean];
        if (gLogBuffer.length > kDDMaxLogChars) {
            NSUInteger excess = gLogBuffer.length - (kDDMaxLogChars * 3 / 4);
            [gLogBuffer deleteCharactersInRange:NSMakeRange(0, excess)];
        }
        DDScheduleLogNotificationLocked();
    });
}

void DDLogf(NSString *format, ...) {
    if (!format) return;
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    static NSDateFormatter *df = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"HH:mm:ss";
    });
    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [df stringFromDate:NSDate.date], msg];
    if (gRedirectActive) {
        const char *u = line.UTF8String;
        if (u) {
            fputs(u, stdout);
            fflush(stdout);
        }
    } else {
        NSLog(@"%@", msg);
        DDAppendLogText(line);
    }
}

NSString *DDCurrentLogSnapshot(void) {
    DDInitLogQueue();
    __block NSString *snap = nil;
    dispatch_sync(gLogQueue, ^{
        snap = [gLogBuffer copy];
    });
    return snap ?: @"";
}

void DDClearLogBuffer(void) {
    DDInitLogQueue();
    dispatch_async(gLogQueue, ^{
        [gLogBuffer setString:@""];
        DDScheduleLogNotificationLocked();
    });
}

static void DDFlushLogAtExit(void) {
    fflush(stdout);
    fflush(stderr);
    if (gLogFileFd >= 0) {
        fsync(gLogFileFd);
    }
}

void DDStartStdioRedirect(NSString *logPath) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DDInitLogQueue();
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *prev = DDPrevLogPath();
        if ([fm fileExistsAtPath:logPath]) {
            [fm removeItemAtPath:prev error:nil];
            [fm moveItemAtPath:logPath toPath:prev error:nil];
        }
        int fd = open(logPath.UTF8String, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (fd < 0) {
            NSLog(@"[Log] Failed to open %@: %s", logPath, strerror(errno));
            return;
        }
        gLogFileFd = fd;
        atexit(DDFlushLogAtExit);

        int pipeFds[2] = { -1, -1 };
        if (pipe(pipeFds) != 0) {
            NSLog(@"[Log] pipe() failed: %s", strerror(errno));
            return;
        }
        dup2(pipeFds[1], STDOUT_FILENO);
        dup2(pipeFds[1], STDERR_FILENO);
        close(pipeFds[1]);
        setvbuf(stdout, NULL, _IOLBF, 0);
        setvbuf(stderr, NULL, _IONBF, 0);
        gRedirectActive = YES;

        int readFd = pipeFds[0];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            char buf[4096];
            NSMutableData *pending = [NSMutableData data];
            for (;;) {
                ssize_t n = read(readFd, buf, sizeof(buf));
                if (n <= 0) {
                    if (n < 0 && errno == EINTR) continue;
                    break;
                }
                [pending appendBytes:buf length:(NSUInteger)n];
                // Split on newline so sensitive tokens spanning reads are redacted cleanly.
                const uint8_t *bytes = (const uint8_t *)pending.bytes;
                NSUInteger len = pending.length;
                NSUInteger lastNL = NSNotFound;
                for (NSUInteger i = len; i > 0; i--) {
                    if (bytes[i - 1] == '\n') {
                        lastNL = i;
                        break;
                    }
                }
                NSUInteger emitLen = (lastNL != NSNotFound) ? lastNL : (len >= 4096 ? len : 0);
                if (emitLen > 0) {
                    NSString *chunk = [[NSString alloc] initWithBytes:bytes
                                                               length:emitLen
                                                             encoding:NSUTF8StringEncoding];
                    if (!chunk) {
                        chunk = [[NSString alloc] initWithBytes:bytes
                                                         length:emitLen
                                                       encoding:NSISOLatin1StringEncoding];
                    }
                    if (chunk) DDAppendLogText(chunk);
                    [pending replaceBytesInRange:NSMakeRange(0, emitLen) withBytes:NULL length:0];
                }
            }
            if (pending.length > 0) {
                NSString *tail = [[NSString alloc] initWithData:pending encoding:NSUTF8StringEncoding]
                                 ?: [[NSString alloc] initWithData:pending encoding:NSISOLatin1StringEncoding];
                if (tail) DDAppendLogText(tail);
            }
            close(readFd);
        });
    });
}

static void DDUncaughtExceptionHandler(NSException *e) {
    NSString *dump = [NSString stringWithFormat:@"\n[FATAL NSException] %@: %@\n%@\n",
                      e.name, e.reason, [e.callStackSymbols componentsJoinedByString:@"\n"]];
    if (gLogFileFd >= 0) {
        const char *u = dump.UTF8String;
        if (u) {
            (void)write(gLogFileFd, u, strlen(u));
            fsync(gLogFileFd);
        }
    }
    fprintf(stderr, "%s", dump.UTF8String ?: "");
    fflush(stderr);
}

void DDInstallRuntimeGuards(void) {
    NSSetUncaughtExceptionHandler(DDUncaughtExceptionHandler);
    (void)DDResolvConfPath();
}

void DDRestoreJVMSignals(void) {
    // HotSpot installs its own implicit-null/safepoint handlers; clear prior overrides.
    signal(SIGSEGV, SIG_DFL);
    signal(SIGBUS, SIG_DFL);
    signal(SIGILL, SIG_DFL);
    signal(SIGFPE, SIG_DFL);
    signal(SIGPIPE, SIG_DFL);
}

NSString *DDResolvConfPath(void) {
    static NSString *path = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        path = [DDCachesDir() stringByAppendingPathComponent:@"resolv.conf"];
        NSString *contents = @"nameserver 1.1.1.1\nnameserver 8.8.8.8\nnameserver 8.8.4.4\n";
        [contents writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    });
    return path;
}
