#import "dd_common.h"

#import <Security/Security.h>
#import <WebKit/WebKit.h>
#include <sys/stat.h>

static NSString *const kMSClientId    = @"00000000402b5328";
static NSString *const kMSRedirectURI = @"https://login.live.com/oauth20_desktop.srf";
static NSString *const kMSScope       = @"XboxLive.signin offline_access";
static NSString *const kKeychainSvc   = @"vn.starling.droiddirect03.auth";
static NSString *const kKeychainAcct  = @"microsoft-session";
static NSString *const kDDAuthDomain  = @"vn.starling.droiddirect.auth";

static NSError *DDAuthError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:kDDAuthDomain
                               code:code
                           userInfo:@{ NSLocalizedDescriptionKey: msg ?: @"Authentication error" }];
}

static NSString *DDURLEncode(NSString *s) {
    NSMutableCharacterSet *allowed = [NSCharacterSet.URLQueryAllowedCharacterSet mutableCopy];
    [allowed removeCharactersInString:@"+&=?/#"];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

static NSData *DDFormBody(NSDictionary<NSString *, NSString *> *fields) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *k in fields) {
        [parts addObject:[NSString stringWithFormat:@"%@=%@", DDURLEncode(k), DDURLEncode(fields[k])]];
    }
    return [[parts componentsJoinedByString:@"&"] dataUsingEncoding:NSUTF8StringEncoding];
}

static NSString *DDExtractQueryParam(NSURL *url, NSString *name) {
    NSURLComponents *comps = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    for (NSURLQueryItem *item in comps.queryItems) {
        if ([item.name isEqualToString:name]) return item.value;
    }
    return nil;
}

@implementation DDAccount

+ (instancetype)demoAccount {
    DDAccount *a = [[DDAccount alloc] init];
    a.username = @"Player";
    a.uuid = @"00000000000030008000000000000001";
    a.accessToken = @"0";
    a.refreshToken = @"";
    a.expiresAtMs = 0;
    a.isDemo = YES;
    return a;
}

- (BOOL)isTokenFresh {
    if (self.isDemo) return YES;
    if (!self.accessToken.length) return NO;
    double nowMs = NSDate.date.timeIntervalSince1970 * 1000.0;
    return nowMs < (self.expiresAtMs - 60000.0);
}

- (NSDictionary *)toDictionary {
    return @{
        @"username": self.username ?: @"",
        @"uuid": self.uuid ?: @"",
        @"accessToken": self.accessToken ?: @"",
        @"refreshToken": self.refreshToken ?: @"",
        @"expiresAtMs": @(self.expiresAtMs),
    };
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)d {
    if (![d isKindOfClass:[NSDictionary class]]) return nil;
    NSString *u = d[@"username"];
    NSString *uid = d[@"uuid"];
    if (!u.length || !uid.length) return nil;
    DDAccount *a = [[DDAccount alloc] init];
    a.username = u;
    a.uuid = uid;
    a.accessToken = d[@"accessToken"] ?: @"";
    a.refreshToken = d[@"refreshToken"] ?: @"";
    a.expiresAtMs = [d[@"expiresAtMs"] doubleValue];
    a.isDemo = NO;
    return a;
}

@end

// MARK: - WKWebView OAuth Controller

@interface DDMSLoginViewController : UIViewController <WKNavigationDelegate>
@property (nonatomic, strong) NSURL *authURL;
@property (nonatomic, copy) void (^onCode)(NSString *_Nullable code, NSError *_Nullable error);
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) BOOL finished;
@end

@implementation DDMSLoginViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DDBgColor();
    self.title = @"Đăng nhập Microsoft";

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"Đóng" style:UIBarButtonItemStylePlain target:self action:@selector(cancelTapped)];
    UIBarButtonItem *safariBtn = [[UIBarButtonItem alloc]
        initWithTitle:@"Safari" style:UIBarButtonItemStylePlain target:self action:@selector(openSafariTapped)];
    UIBarButtonItem *pasteBtn = [[UIBarButtonItem alloc]
        initWithTitle:@"Dán URL" style:UIBarButtonItemStylePlain target:self action:@selector(pasteURLTapped)];
    self.navigationItem.rightBarButtonItems = @[ pasteBtn, safariBtn ];

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    cfg.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    self.webView = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:cfg];
    self.webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.webView.navigationDelegate = self;
    [self.view addSubview:self.webView];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.center = self.view.center;
    self.spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                                    UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [self.spinner startAnimating];
    [self.view addSubview:self.spinner];

    [self.webView loadRequest:[NSURLRequest requestWithURL:self.authURL]];
}

- (void)finishWithCode:(NSString *_Nullable)code error:(NSError *_Nullable)error {
    if (self.finished) return;
    self.finished = YES;
    void (^cb)(NSString *, NSError *) = self.onCode;
    self.onCode = nil;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(code, error);
    }];
}

- (void)cancelTapped {
    [self finishWithCode:nil error:nil];
}

- (void)openSafariTapped {
    [UIApplication.sharedApplication openURL:self.authURL options:@{} completionHandler:nil];
}

- (void)pasteURLTapped {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"Dán URL chuyển hướng"
                         message:@"Nếu WebView gặp lỗi dưới TrollStore no-sandbox, hãy đăng nhập trong Safari rồi sao chép URL trang trắng (login.live.com/oauth20_desktop.srf?code=...) dán vào đây."
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"https://login.live.com/oauth20_desktop.srf?code=...";
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"Xác nhận" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *raw = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSURL *u = [NSURL URLWithString:raw ?: @""];
        NSString *code = u ? DDExtractQueryParam(u, @"code") : nil;
        if (code.length) {
            [weakSelf finishWithCode:code error:nil];
        } else {
            [weakSelf finishWithCode:nil error:DDAuthError(10, @"URL không chứa tham số code=")];
        }
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)webView:(WKWebView *)webView
decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = navigationAction.request.URL;
    if ([url.absoluteString hasPrefix:kMSRedirectURI]) {
        decisionHandler(WKNavigationActionPolicyCancel);
        NSString *code = DDExtractQueryParam(url, @"code");
        NSString *err = DDExtractQueryParam(url, @"error");
        if (code.length) {
            [self finishWithCode:code error:nil];
        } else {
            NSString *desc = DDExtractQueryParam(url, @"error_description") ?: err ?: @"Đăng nhập thất bại";
            [self finishWithCode:nil error:DDAuthError(11, desc)];
        }
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    [self.spinner stopAnimating];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self.spinner stopAnimating];
    if (error.code == NSURLErrorCancelled || self.finished) return;
    DDLogf(@"[Auth] WebView error: %@", error.localizedDescription);
}

@end

// MARK: - Auth Manager

@interface DDAuthManager ()
@property (nonatomic, strong, readwrite, nullable) DDAccount *currentAccount;
@property (nonatomic, assign, readwrite) BOOL isBusy;
@property (nonatomic, copy, readwrite, nullable) NSString *statusMessage;
@end

@implementation DDAuthManager

+ (instancetype)shared {
    static DDAuthManager *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        inst = [[DDAuthManager alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _currentAccount = [self loadSavedAccount];
    }
    return self;
}

- (NSURL *)microsoftAuthorizeURL {
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://login.live.com/oauth20_authorize.srf"];
    c.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"client_id" value:kMSClientId],
        [NSURLQueryItem queryItemWithName:@"response_type" value:@"code"],
        [NSURLQueryItem queryItemWithName:@"redirect_uri" value:kMSRedirectURI],
        [NSURLQueryItem queryItemWithName:@"scope" value:kMSScope],
        [NSURLQueryItem queryItemWithName:@"prompt" value:@"select_account"],
    ];
    return c.URL;
}

- (void)setStatus:(NSString *_Nullable)msg busy:(BOOL)busy {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.statusMessage = msg;
        self.isBusy = busy;
        [NSNotificationCenter.defaultCenter postNotificationName:DDAuthChangedNotification object:nil];
    });
}

- (void)saveAccount:(DDAccount *)account {
    if (!account || account.isDemo) return;
    NSData *data = [NSJSONSerialization dataWithJSONObject:[account toDictionary] options:0 error:nil];
    if (!data) return;

    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kKeychainSvc,
        (__bridge id)kSecAttrAccount: kKeychainAcct,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
    NSMutableDictionary *add = [query mutableCopy];
    add[(__bridge id)kSecValueData] = data;
    add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
    OSStatus st = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
    if (st == errSecSuccess) {
        [NSFileManager.defaultManager removeItemAtPath:DDAuthFallbackPath() error:nil];
        return;
    }
    // TrollStore unsandboxed binaries may return -34018 on Keychain writes.
    DDLogf(@"[Auth] Keychain write returned %d; saving 0600 fallback file", (int)st);
    NSString *path = DDAuthFallbackPath();
    if ([data writeToFile:path options:NSDataWritingAtomic error:nil]) {
        chmod(path.UTF8String, 0600);
    }
}

- (nullable DDAccount *)loadSavedAccount {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kKeychainSvc,
        (__bridge id)kSecAttrAccount: kKeychainAcct,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) == errSecSuccess && result) {
        NSData *data = (__bridge_transfer NSData *)result;
        NSDictionary *d = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        DDAccount *a = [DDAccount fromDictionary:d];
        if (a) return a;
    }
    NSData *fallback = [NSData dataWithContentsOfFile:DDAuthFallbackPath()];
    if (fallback) {
        NSDictionary *d = [NSJSONSerialization JSONObjectWithData:fallback options:0 error:nil];
        return [DDAccount fromDictionary:d];
    }
    return nil;
}

- (void)signOut {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kKeychainSvc,
        (__bridge id)kSecAttrAccount: kKeychainAcct,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
    [NSFileManager.defaultManager removeItemAtPath:DDAuthFallbackPath() error:nil];
    dispatch_async(dispatch_get_main_queue(), ^{
        self.currentAccount = nil;
        self.statusMessage = nil;
        [NSNotificationCenter.defaultCenter postNotificationName:DDAuthChangedNotification object:nil];
    });
}

- (void)presentMicrosoftLoginFrom:(UIViewController *)presenter
                       completion:(void (^)(DDAccount *_Nullable, NSError *_Nullable))completion {
    if (self.isBusy) {
        if (completion) completion(nil, DDAuthError(1, @"Đang xử lý đăng nhập..."));
        return;
    }
    DDMSLoginViewController *vc = [[DDMSLoginViewController alloc] init];
    vc.authURL = [self microsoftAuthorizeURL];
    __weak typeof(self) weakSelf = self;
    vc.onCode = ^(NSString *code, NSError *err) {
        if (err) {
            if (completion) completion(nil, err);
            return;
        }
        if (!code.length) {
            if (completion) completion(nil, nil);
            return;
        }
        [weakSelf exchangeGrant:@{
            @"grant_type": @"authorization_code",
            @"code": code,
            @"redirect_uri": kMSRedirectURI,
        } completion:completion];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [presenter presentViewController:nav animated:YES completion:nil];
}

- (void)completeWithRedirectURLString:(NSString *)urlString
                           completion:(void (^)(DDAccount *_Nullable, NSError *_Nullable))completion {
    NSURL *u = [NSURL URLWithString:urlString ?: @""];
    NSString *code = u ? DDExtractQueryParam(u, @"code") : nil;
    if (!code.length) {
        if (completion) completion(nil, DDAuthError(10, @"Không tìm thấy mã code trong URL"));
        return;
    }
    [self exchangeGrant:@{
        @"grant_type": @"authorization_code",
        @"code": code,
        @"redirect_uri": kMSRedirectURI,
    } completion:completion];
}

- (void)refreshIfNeededWithCompletion:(void (^)(DDAccount *_Nullable, NSError *_Nullable))completion {
    DDAccount *cur = self.currentAccount;
    if (!cur || cur.isDemo) {
        if (completion) completion(cur, nil);
        return;
    }
    if (cur.isTokenFresh) {
        if (completion) completion(cur, nil);
        return;
    }
    if (!cur.refreshToken.length) {
        if (completion) completion(nil, DDAuthError(2, @"Phiên Microsoft đã hết hạn, vui lòng đăng nhập lại."));
        return;
    }
    [self exchangeGrant:@{
        @"grant_type": @"refresh_token",
        @"refresh_token": cur.refreshToken,
        @"scope": kMSScope,
    } completion:completion];
}

- (void)postJSON:(NSString *)urlStr
            body:(NSDictionary *)body
      completion:(void (^)(NSDictionary *_Nullable, NSInteger, NSError *_Nullable))completion {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 30;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
        if (err) { completion(nil, code, err); return; }
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        completion([json isKindOfClass:[NSDictionary class]] ? json : nil, code, nil);
    }] resume];
}

- (void)exchangeGrant:(NSDictionary<NSString *, NSString *> *)grant
           completion:(void (^)(DDAccount *_Nullable, NSError *_Nullable))completion {
    [self setStatus:@"Đang đổi token Microsoft..." busy:YES];
    NSMutableDictionary *fields = [grant mutableCopy];
    fields[@"client_id"] = kMSClientId;

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://login.live.com/oauth20_token.srf"]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 30;
    [req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = DDFormBody(fields);

    void (^fail)(NSError *) = ^(NSError *e) {
        [self setStatus:nil busy:NO];
        DDLogf(@"[Auth] Failed: %@", e.localizedDescription);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(nil, e);
        });
    };

    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err) { fail(err); return; }
        NSDictionary *ms = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *msAccess = ms[@"access_token"];
        NSString *msRefresh = ms[@"refresh_token"] ?: grant[@"refresh_token"] ?: @"";
        if (!msAccess.length) {
            fail(DDAuthError(20, ms[@"error_description"] ?: @"Không lấy được token Microsoft."));
            return;
        }
        [self setStatus:@"Đang xác thực Xbox Live..." busy:YES];
        [self postJSON:@"https://user.auth.xboxlive.com/user/authenticate"
                  body:@{
                      @"Properties": @{
                          @"AuthMethod": @"RPS",
                          @"SiteName": @"user.auth.xboxlive.com",
                          @"RpsTicket": [@"d=" stringByAppendingString:msAccess],
                      },
                      @"RelyingParty": @"http://auth.xboxlive.com",
                      @"TokenType": @"JWT",
                  }
            completion:^(NSDictionary *xbl, NSInteger status, NSError *xErr) {
            if (xErr) { fail(xErr); return; }
            NSString *xblToken = xbl[@"Token"];
            NSArray *xui = xbl[@"DisplayClaims"][@"xui"];
            NSString *uhs = ([xui isKindOfClass:[NSArray class]] && xui.count > 0) ? xui[0][@"uhs"] : nil;
            if (!xblToken.length || !uhs.length || status >= 400) {
                fail(DDAuthError(21, [NSString stringWithFormat:@"Xbox Live thất bại (HTTP %ld).", (long)status]));
                return;
            }
            [self setStatus:@"Đang lấy XSTS token..." busy:YES];
            [self postJSON:@"https://xsts.auth.xboxlive.com/xsts/authorize"
                      body:@{
                          @"Properties": @{
                              @"SandboxId": @"RETAIL",
                              @"UserTokens": @[ xblToken ],
                          },
                          @"RelyingParty": @"rp://api.minecraftservices.com/",
                          @"TokenType": @"JWT",
                      }
                completion:^(NSDictionary *xsts, NSInteger sCode, NSError *sErr) {
                if (sErr) { fail(sErr); return; }
                NSString *xstsToken = xsts[@"Token"];
                if (!xstsToken.length || sCode >= 400) {
                    long long codeNum = [xsts[@"XErr"] longLongValue];
                    NSString *msg = @"Xác thực XSTS thất bại.";
                    if (codeNum == 2148916233LL) msg = @"Tài khoản này chưa có hồ sơ Xbox. Hãy đăng nhập xbox.com để tạo gamertag.";
                    else if (codeNum == 2148916235LL) msg = @"Xbox Live không khả dụng tại khu vực tài khoản này.";
                    else if (codeNum == 2148916238LL) msg = @"Tài khoản trẻ em cần được thêm vào nhóm gia đình Microsoft.";
                    fail(DDAuthError(22, msg));
                    return;
                }
                [self setStatus:@"Đang đăng nhập Minecraft Services..." busy:YES];
                [self postJSON:@"https://api.minecraftservices.com/authentication/login_with_xbox"
                          body:@{ @"identityToken": [NSString stringWithFormat:@"XBL3.0 x=%@;%@", uhs, xstsToken] }
                    completion:^(NSDictionary *mc, NSInteger mCode, NSError *mErr) {
                    if (mErr) { fail(mErr); return; }
                    NSString *mcToken = mc[@"access_token"];
                    double expiresIn = [mc[@"expires_in"] doubleValue];
                    if (expiresIn <= 0) expiresIn = 86400;
                    if (!mcToken.length || mCode >= 400) {
                        fail(DDAuthError(23, [NSString stringWithFormat:@"Minecraft Services từ chối (HTTP %ld).", (long)mCode]));
                        return;
                    }
                    [self setStatus:@"Đang tải hồ sơ Minecraft..." busy:YES];
                    NSMutableURLRequest *pReq = [NSMutableURLRequest requestWithURL:
                                                 [NSURL URLWithString:@"https://api.minecraftservices.com/minecraft/profile"]];
                    pReq.timeoutInterval = 30;
                    [pReq setValue:[@"Bearer " stringByAppendingString:mcToken] forHTTPHeaderField:@"Authorization"];
                    [[NSURLSession.sharedSession dataTaskWithRequest:pReq completionHandler:^(NSData *pData, NSURLResponse *pResp, NSError *pErr) {
                        NSInteger pCode = [(NSHTTPURLResponse *)pResp statusCode];
                        if (pErr) { fail(pErr); return; }
                        if (pCode == 404) {
                            fail(DDAuthError(24, @"Tài khoản Microsoft này chưa sở hữu Minecraft Java Edition (có thể chơi thử chế độ Demo)."));
                            return;
                        }
                        NSDictionary *prof = pData ? [NSJSONSerialization JSONObjectWithData:pData options:0 error:nil] : nil;
                        NSString *name = prof[@"name"];
                        NSString *uid = prof[@"id"];
                        if (!name.length || !uid.length) {
                            fail(DDAuthError(25, @"Không đọc được hồ sơ Minecraft."));
                            return;
                        }
                        DDAccount *acct = [[DDAccount alloc] init];
                        acct.username = name;
                        acct.uuid = [uid stringByReplacingOccurrencesOfString:@"-" withString:@""];
                        acct.accessToken = mcToken;
                        acct.refreshToken = msRefresh;
                        acct.expiresAtMs = NSDate.date.timeIntervalSince1970 * 1000.0 + expiresIn * 1000.0;
                        acct.isDemo = NO;
                        [self saveAccount:acct];
                        DDLogf(@"[Auth] Signed in as %@ (%@)", acct.username, acct.uuid);
                        dispatch_async(dispatch_get_main_queue(), ^{
                            self.currentAccount = acct;
                            self.statusMessage = nil;
                            self.isBusy = NO;
                            [NSNotificationCenter.defaultCenter postNotificationName:DDAuthChangedNotification object:nil];
                            if (completion) completion(acct, nil);
                        });
                    }] resume];
                }];
            }];
        }];
    }] resume];
}

@end
