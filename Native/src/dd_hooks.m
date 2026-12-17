#import "dd_common.h"

#import <CommonCrypto/CommonDigest.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static const NSUInteger kDDMaxLogChars = 256 * 1024;
static const NSUInteger kDDTrimmedLogChars = 64 * 1024;
static const unsigned long long kDDMaxPrevLogBytes = 2ULL * 1024ULL * 1024ULL;
static const NSUInteger kDDKeepPrevLogBytes = 512 * 1024;

static dispatch_queue_t gLogQueue = nil;
static NSMutableString *gLogBuffer = nil;
static BOOL gNotifyScheduled = NO;
static int gLogFileFd = -1;
static BOOL gRedirectActive = NO;

@implementation DDCrashAnalysis
@end

static void DDInitLogQueue(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gLogQueue = dispatch_queue_create("vn.starling.droiddirect.log", DISPATCH_QUEUE_SERIAL);
        gLogBuffer = [NSMutableString stringWithCapacity:32768];
    });
}

BOOL DDVerifyFileSHA1(NSString *path, NSString *_Nullable expectedSha1, long long expectedSize) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
    if (!attrs) return NO;
    if (expectedSize > 0 && (long long)attrs.fileSize != expectedSize) return NO;
    if (!expectedSha1.length) return attrs.fileSize > 0;

    NSInputStream *stream = [NSInputStream inputStreamWithFileAtPath:path];
    if (!stream) return NO;
    [stream open];
    CC_SHA1_CTX ctx;
    CC_SHA1_Init(&ctx);
    uint8_t buf[32768];
    while (stream.hasBytesAvailable) {
        NSInteger n = [stream read:buf maxLength:sizeof(buf)];
        if (n < 0) { [stream close]; return NO; }
        if (n == 0) break;
        CC_SHA1_Update(&ctx, buf, (CC_LONG)n);
    }
    [stream close];
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1_Final(digest, &ctx);
    char hex[CC_SHA1_DIGEST_LENGTH * 2 + 1];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) {
        snprintf(hex + i * 2, 3, "%02x", digest[i]);
    }
    return [expectedSha1.lowercaseString isEqualToString:@(hex)];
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
        reJson = [NSRegularExpression regularExpressionWithPattern:@"(\"(?:access|refresh)_?[Tt]oken\"\\s*:\\s*\")([^\"]+)(\")"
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

void DDTrimMemoryCaches(BOOL aggressive) {
    [NSURLCache.sharedURLCache removeAllCachedResponses];
    [DDContentManager.shared clearIconCache];
    DDInitLogQueue();
    dispatch_async(gLogQueue, ^{
        NSUInteger keep = aggressive ? (kDDTrimmedLogChars / 2) : kDDTrimmedLogChars;
        if (gLogBuffer.length > keep) {
            [gLogBuffer deleteCharactersInRange:NSMakeRange(0, gLogBuffer.length - keep)];
        }
    });
    DDLogf(@"[Mem] Trimmed URL/icon/log caches (aggressive=%@)", aggressive ? @"YES" : @"NO");
}

static void DDTrimFileTailIfLarge(NSString *path) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
    if (!attrs || attrs.fileSize <= kDDMaxPrevLogBytes) return;
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return;
    unsigned long long offset = attrs.fileSize - kDDKeepPrevLogBytes;
    [fh seekToFileOffset:offset];
    NSData *tail = [fh readDataToEndOfFile];
    [fh closeFile];
    if (tail.length) {
        NSMutableData *out = [NSMutableData dataWithData:[@"... [log truncated to last 512 KB] ...\n" dataUsingEncoding:NSUTF8StringEncoding]];
        [out appendData:tail];
        [out writeToFile:path atomically:YES];
    }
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
            DDTrimFileTailIfLarge(prev);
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

static NSString *DDExtractMatchingLine(NSString *text, NSString *needle) {
    NSRange r = [text rangeOfString:needle options:NSCaseInsensitiveSearch | NSBackwardsSearch];
    if (r.location == NSNotFound) return @"";
    NSRange lineRange = [text lineRangeForRange:r];
    NSString *line = [[text substringWithRange:lineRange] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (line.length > 220) line = [[line substringToIndex:220] stringByAppendingString:@"..."];
    return line;
}

static DDCrashAnalysis *DDMakeCrash(NSString *code, NSString *title, NSString *suggestion,
                                    NSString *excerpt, NSString *_Nullable fixKey, NSString *_Nullable fixLabel) {
    DDCrashAnalysis *a = [[DDCrashAnalysis alloc] init];
    a.code = code;
    a.title = title;
    a.suggestion = suggestion;
    a.excerpt = excerpt ?: @"";
    a.fixActionKey = fixKey;
    a.fixActionLabel = fixLabel;
    return a;
}

static NSString *DDStripBenignLogLines(NSString *text) {
    NSArray<NSString *> *lines = [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    NSMutableArray<NSString *> *kept = [NSMutableArray arrayWithCapacity:lines.count];
    BOOL inLibDirListing = NO;
    for (NSString *line in lines) {
        NSString *trim = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([trim hasPrefix:@"-- Library directory contents --"]) {
            inLibDirListing = YES;
            continue;
        }
        if (inLibDirListing) {
            if ([trim hasPrefix:@"-- "] || [trim hasPrefix:@"Stacktrace:"] || [trim hasPrefix:@"---- "]) {
                inLibDirListing = NO;
            } else {
                continue;
            }
        }
        // MC 26.3's crash dump lists every bundled dylib/framework with these benign suffixes.
        if ([trim hasSuffix:@": unknown type"] || [trim hasSuffix:@": not a file"]) {
            continue;
        }
        [kept addObject:line];
    }
    return [kept componentsJoinedByString:@"\n"];
}

static NSString *DDExtractCrashReportSummary(NSString *text) {
    NSRange hdr = [text rangeOfString:@"---- Minecraft Crash Report ----" options:NSBackwardsSearch];
    if (hdr.location == NSNotFound) return @"";
    NSString *sub = [text substringFromIndex:hdr.location];
    NSArray<NSString *> *lines = [sub componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    NSString *desc = nil;
    NSString *exc = nil;
    NSString *causedBy = nil;
    for (NSUInteger i = 0; i < lines.count && i < 60; i++) {
        NSString *trim = [lines[i] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!trim.length) continue;
        if (!desc && [trim hasPrefix:@"Description:"]) {
            desc = trim;
            continue;
        }
        if (desc && !exc) {
            if ([trim hasPrefix:@"-- "]) break;
            if ([trim hasPrefix:@"at "]) continue;
            exc = trim;
            continue;
        }
        if (exc && !causedBy && [trim hasPrefix:@"Caused by:"]) {
            causedBy = trim;
            break;
        }
        if ([trim hasPrefix:@"-- System Details --"] || [trim hasPrefix:@"-- Head --"]) {
            break;
        }
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (desc.length) [parts addObject:desc];
    if (exc.length) [parts addObject:exc];
    if (causedBy.length) [parts addObject:causedBy];
    NSString *joined = [parts componentsJoinedByString:@"\n"];
    if (joined.length > 360) joined = [[joined substringToIndex:360] stringByAppendingString:@"..."];
    return joined;
}

DDCrashAnalysis *_Nullable DDAnalyzeLogText(NSString *_Nullable logText) {
    if (!logText.length) return nil;
    // Focus on the last 96 KB where failures occur, and strip benign library directory dumps
    // (e.g. "libspirv-cross.dylib: unknown type") so they never mask the real exception.
    NSString *rawTail = (logText.length > 98304) ? [logText substringFromIndex:logText.length - 98304] : logText;
    NSString *tail = DDStripBenignLogLines(rawTail);
    NSString *crashSummary = DDExtractCrashReportSummary(tail);
    NSString *searchTarget = crashSummary.length ? [crashSummary stringByAppendingFormat:@"\n%@", tail] : tail;

    struct {
        const char *needle;
        const char *code;
        const char *title;
        const char *suggestion;
        const char *fixKey;
        const char *fixLabel;
    } rules[] = {
        { "OutOfMemoryError", "oom", "Hết RAM JVM (OutOfMemoryError)",
          "Heap không đủ hoặc iOS hết bộ nhớ khả dụng. Hãy chuyển sang preset Siêu mượt và hạ Heap / tầm nhìn.",
          "lower_ram", "Hạ RAM & Preset mượt" },
        { "Could not reserve enough space", "reserve_oom", "Không cấp phát đủ Heap JVM",
          "Giá trị -Xmx đang cao hơn RAM iOS cho phép. Nếu đang dùng OpenGL/MobileGlues, ANGLE chiếm thêm ~1.3 GB off-heap.",
          "lower_ram", "Giảm -Xmx an toàn" },
        { "shaderc_compile_options_set_max_id_bound", "old_shaderc", "libshaderc.dylib quá cũ",
          "Minecraft 26.3 yêu cầu libshaderc v2026.4+. Hãy cài bản .tipa mới từ GitHub Actions 'Build iOS'.",
          NULL, NULL },
        { "A required function is missing:", "missing_fn", "Thiếu hàm native trong thư viện (.dylib)",
          "Một thư viện .dylib trong gói đang cũ hơn phiên bản LWJGL mà game yêu cầu. Hãy xem log chi tiết bên dưới.",
          NULL, NULL },
        { "Loading library OpenGL", "load_opengl", "Lỗi nạp OpenGL khi khởi động MC 26.3",
          "MC 26.3 luôn nạp OpenGL lúc khởi động (kể cả khi chọn Vulkan). Hãy thử đổi sang OpenGL (MobileGlues) hoặc cài bản .tipa full mới nhất.",
          "switch_opengl", "Chuyển sang OpenGL" },
        { "Failed to locate library: OpenGL", "missing_opengl", "Không tìm thấy thư viện OpenGL",
          "iOS không có OpenGL.framework hệ thống; cần libmobileglues.dylib và ANGLE trong Frameworks/. Hãy cập nhật bản .tipa mới nhất.",
          "switch_opengl", "Chuyển sang OpenGL" },
        { "Loading library vma", "load_vma", "Lỗi nạp thư viện VMA (LWJGL 3.4.3)",
          "Kiểm tra liblwjgl_vma.dylib có khớp LWJGL 3.4.3 hay không (mở tab Log -> Test dylib).",
          NULL, NULL },
        { "Loading library spvc", "load_spvc", "Lỗi nạp SPIRV-Cross (libspirv-cross.dylib)",
          "Kiểm tra libspirv-cross.dylib trong Frameworks/ (mở tab Log -> Test dylib).",
          NULL, NULL },
        { "Failed to locate library: libspirv-cross", "missing_spvc", "Thiếu libspirv-cross.dylib",
          "Cần bản .tipa đầy đủ từ GitHub Actions 'Build iOS' (không dùng bản --ui-only).",
          NULL, NULL },
        { "Loading library shaderc", "load_shaderc", "Lỗi nạp Shaderc (libshaderc.dylib)",
          "Kiểm tra libshaderc.dylib v2026.4 trong Frameworks/ (mở tab Log -> Test dylib).",
          NULL, NULL },
        { "Loading library SDL", "load_sdl", "Lỗi nạp SDL3 (libSDL3.dylib)",
          "Kiểm tra libSDL3.dylib và lwjgl-sdl JAR trong thư mục libraries/.",
          "reinstall_version", "Kiểm tra lại file game" },
        { "Loading library freetype", "load_freetype", "Lỗi nạp FreeType (libfreetype.dylib)",
          "Kiểm tra libfreetype.dylib trong Frameworks/ và xem chi tiết lỗi ở tab Log.",
          NULL, NULL },
        { "Loading library OpenAL", "load_openal", "Lỗi nạp OpenAL (libopenal.dylib)",
          "Kiểm tra libopenal.dylib trong Frameworks/ (mở tab Log -> Test dylib).",
          NULL, NULL },
        { "Loading library STB", "load_stb", "Lỗi nạp STB (liblwjgl_stb.dylib)",
          "Kiểm tra liblwjgl_stb.dylib (LWJGL 3.4.3) trong Frameworks/.",
          NULL, NULL },
        { "OpenGL library already loaded", "gl_already_loaded", "Xung đột thư viện OpenGL giữa SDL3 & LWJGL",
          "Đóng hẳn app rồi mở lại để SDL3 và LWJGL dùng chung cùng một đường dẫn libmobileglues.dylib.",
          "switch_vulkan", "Đổi sang Vulkan" },
        { "BackendCreationException", "backend_fail", "Không khởi tạo được backend đồ họa",
          "Thử đổi giữa Vulkan (MoltenVK 1.4.2) và OpenGL (MobileGlues), hoặc xóa cache shader MobileGlues.",
          "switch_opengl", "Thử OpenGL (MobileGlues)" },
        { "No context is current", "gl_no_ctx", "Mất ngữ cảnh OpenGL (thường do mod shader khi chạy Vulkan)",
          "Mod Iris/Sodium yêu cầu OpenGL (MobileGlues). Hãy đổi backend sang OpenGL.",
          "switch_opengl", "Chuyển sang OpenGL" },
        { "GL_FRAMEBUFFER_INCOMPLETE", "mg_fbo", "Lỗi framebuffer MobileGlues",
          "Tắt Ext Direct State Access và xóa cache GLSL cũ của MobileGlues.",
          "clear_mg_cache", "Xóa cache MobileGlues" },
        { "VK_ERROR_", "vk_err", "Lỗi Vulkan / MoltenVK",
          "Thử tắt Fast Math MoltenVK, hoặc đổi sang OpenGL (MobileGlues) nếu shader gặp sự cố.",
          "switch_opengl", "Thử OpenGL (MobileGlues)" },
        { "UnsupportedClassVersionError", "java_ver", "Sai phiên bản Java",
          "Minecraft 26.3 yêu cầu OpenJDK 25. Kiểm tra lại java-runtime trong gói .app.",
          NULL, NULL },
        { "SecurityException", "sec_err", "Xung đột chữ ký JAR (SecurityException)",
          "Kiểm tra xem có mod hoặc bản ghi đè lớp nằm trong package đã ký của Minecraft không.",
          NULL, NULL },
        { "NoClassDefFoundError", "missing_class", "Thiếu thư viện hoặc mod dependency",
          "Nếu mới cài mod Fabric, hãy cài thêm Fabric API hoặc bấm Kiểm tra/Tải lại phiên bản.",
          "reinstall_version", "Kiểm tra lại file game" },
        { "UnsatisfiedLinkError", "unsatisfied_link", "Không nạp được thư viện native (.dylib)",
          "Chạy 'Test dylib' trong tab Log hoặc xem log phiên trước để biết chính xác file/hàm nào lỗi.",
          NULL, NULL },
        { "A fatal error has been detected by the Java Runtime Environment", "hs_err", "JVM gặp lỗi nghiêm trọng (SIGSEGV/SIGBUS)",
          "Kiểm tra xem JIT đã bật chưa, tắt Fast Math / shader nặng, hoặc giảm RAM -Xmx.",
          "lower_ram", "Áp dụng cấu hình an toàn" },
        { "[FATAL NSException]", "nsexception", "Ứng dụng gặp ngoại lệ UIKit",
          "Hãy mở log phiên trước để kiểm tra chi tiết stack trace.",
          NULL, NULL },
    };

    for (size_t i = 0; i < sizeof(rules) / sizeof(rules[0]); i++) {
        NSString *needle = @(rules[i].needle);
        if ([searchTarget rangeOfString:needle options:NSCaseInsensitiveSearch].location != NSNotFound) {
            NSString *excerpt = crashSummary.length ? crashSummary : DDExtractMatchingLine(tail, needle);
            return DDMakeCrash(@(rules[i].code),
                               @(rules[i].title),
                               @(rules[i].suggestion),
                               excerpt,
                               rules[i].fixKey ? @(rules[i].fixKey) : nil,
                               rules[i].fixLabel ? @(rules[i].fixLabel) : nil);
        }
    }

    if (crashSummary.length > 0) {
        return DDMakeCrash(@"mc_crash",
                           @"Minecraft gặp lỗi khi chạy",
                           @"Bấm 'Xem log' để đọc đầy đủ crash report phiên trước.",
                           crashSummary,
                           NULL, NULL);
    }

    // Detect silent iOS Jetsam termination: JVM launched, never exited cleanly.
    BOOL launched = ([tail rangeOfString:@"Invoking JLI_Launch"].location != NSNotFound);
    BOOL exited = ([tail rangeOfString:@"JLI_Launch returned"].location != NSNotFound);
    if (launched && !exited) {
        BOOL sawLowMem = ([tail rangeOfString:@"LOW MEMORY warning"].location != NSNotFound);
        return DDMakeCrash(@"jetsam",
                           sawLowMem ? @"Phiên trước bị iOS Jetsam đóng (thiếu RAM)" : @"Phiên trước dừng đột ngột (có thể do Jetsam hoặc vuốt đóng)",
                           @"Nếu game tự văng giữa chừng trên iPhone 4 GB RAM, hãy giảm -Xmx (<= 1152 MB với OpenGL hoặc <= 1408 MB với Vulkan) và dùng preset Siêu mượt.",
                           DDExtractMatchingLine(tail, sawLowMem ? @"LOW MEMORY" : @"Invoking JLI_Launch"),
                           @"lower_ram", @"Giảm RAM an toàn");
    }
    return nil;
}

DDCrashAnalysis *_Nullable DDAnalyzePreviousSessionCrash(void) {
    NSString *prev = [NSString stringWithContentsOfFile:DDPrevLogPath() encoding:NSUTF8StringEncoding error:nil];
    return DDAnalyzeLogText(prev);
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
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                                                    object:nil
                                                     queue:nil
                                                usingBlock:^(NSNotification *note) {
        DDTrimMemoryCaches(DDJVMIsRunning());
    }];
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
