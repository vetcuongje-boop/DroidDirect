#import "dd_common.h"

static NSString *const kDDDefaultProfileId = @"default";

@implementation DDProfile

- (NSString *)gameDir {
    if (self.isDefault || [self.profileId isEqualToString:kDDDefaultProfileId]) {
        return DDMinecraftDir();
    }
    return [DDInstancesDir() stringByAppendingPathComponent:self.profileId];
}

- (NSString *)loaderLabel {
    NSString *v = self.versionId ?: @"";
    if ([v hasPrefix:@"fabric-loader-"]) return @"Fabric";
    if ([v hasPrefix:@"quilt-loader-"]) return @"Quilt";
    if ([v hasPrefix:@"neoforge-"] || [v containsString:@"-neoforge-"]) return @"NeoForge";
    return @"Vanilla";
}

- (NSDictionary *)toDictionary {
    return @{
        @"id": self.profileId ?: kDDDefaultProfileId,
        @"name": self.name ?: @"Mặc định",
        @"versionId": self.versionId ?: @DD_DEFAULT_MC,
        @"backend": self.backend ?: @"vulkan",
        @"perfPreset": self.perfPreset ?: @"balanced",
        @"iconSymbol": self.iconSymbol ?: @"cube.fill",
        @"ramMB": @(self.ramMB),
        @"lastPlayedMs": @(self.lastPlayedMs),
        @"isDefault": @(self.isDefault),
    };
}

+ (instancetype)fromDictionary:(NSDictionary *)dict {
    DDProfile *p = [[DDProfile alloc] init];
    p.profileId = [dict[@"id"] isKindOfClass:[NSString class]] ? dict[@"id"] : NSUUID.UUID.UUIDString.lowercaseString;
    p.name = [dict[@"name"] isKindOfClass:[NSString class]] ? dict[@"name"] : @"Hồ sơ";
    p.versionId = [dict[@"versionId"] isKindOfClass:[NSString class]] ? dict[@"versionId"] : @DD_DEFAULT_MC;
    p.backend = [dict[@"backend"] isKindOfClass:[NSString class]] ? dict[@"backend"] : @"vulkan";
    p.perfPreset = [dict[@"perfPreset"] isKindOfClass:[NSString class]] ? dict[@"perfPreset"] : @"balanced";
    p.iconSymbol = [dict[@"iconSymbol"] isKindOfClass:[NSString class]] ? dict[@"iconSymbol"] : @"cube.fill";
    p.ramMB = [dict[@"ramMB"] integerValue];
    p.lastPlayedMs = [dict[@"lastPlayedMs"] doubleValue];
    p.isDefault = [dict[@"isDefault"] boolValue] || [p.profileId isEqualToString:kDDDefaultProfileId];
    return p;
}

@end

@interface DDProfileManager ()
@property (nonatomic, strong) NSMutableArray<DDProfile *> *items;
@property (nonatomic, copy) NSString *activeId;
@end

@implementation DDProfileManager

+ (instancetype)shared {
    static DDProfileManager *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        inst = [[DDProfileManager alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _items = [NSMutableArray array];
        [self reload];
    }
    return self;
}

- (NSString *)storePath {
    return [DDBaseDataDir() stringByAppendingPathComponent:@"profiles.json"];
}

- (NSArray<DDProfile *> *)profiles {
    return [self.items copy];
}

- (DDProfile *)makeDefaultProfile {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    DDProfile *p = [[DDProfile alloc] init];
    p.profileId = kDDDefaultProfileId;
    p.name = @"Mặc định";
    p.versionId = [ud stringForKey:DDPrefSelectedVersion] ?: @DD_DEFAULT_MC;
    p.backend = [ud stringForKey:DDPrefBackend] ?: @"vulkan";
    p.perfPreset = [ud stringForKey:DDPrefPerfPreset] ?: @"balanced";
    p.iconSymbol = @"cube.transparent.fill";
    p.ramMB = 0;
    p.lastPlayedMs = 0;
    p.isDefault = YES;
    return p;
}

- (void)reload {
    [self.items removeAllObjects];
    NSData *data = [NSData dataWithContentsOfFile:[self storePath]];
    NSDictionary *root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    NSArray *raw = [root isKindOfClass:[NSDictionary class]] ? root[@"profiles"] : nil;
    BOOL hasDefault = NO;
    if ([raw isKindOfClass:[NSArray class]]) {
        for (id entry in raw) {
            if (![entry isKindOfClass:[NSDictionary class]]) continue;
            DDProfile *p = [DDProfile fromDictionary:entry];
            if (p.isDefault) hasDefault = YES;
            [self.items addObject:p];
        }
    }
    if (!hasDefault) {
        [self.items insertObject:[self makeDefaultProfile] atIndex:0];
        [self saveQuietly];
    }
    NSString *savedActive = [NSUserDefaults.standardUserDefaults stringForKey:DDPrefActiveProfileId];
    if (!savedActive.length && [root isKindOfClass:[NSDictionary class]]) {
        savedActive = root[@"activeProfileId"];
    }
    self.activeId = savedActive.length ? savedActive : kDDDefaultProfileId;
    if (![self profileById:self.activeId]) {
        self.activeId = self.items.firstObject.profileId;
    }
    DDEnsureGameDirLayout(self.activeProfile.gameDir);
}

- (DDProfile *_Nullable)profileById:(NSString *)profileId {
    for (DDProfile *p in self.items) {
        if ([p.profileId isEqualToString:profileId]) return p;
    }
    return nil;
}

- (DDProfile *)activeProfile {
    DDProfile *p = [self profileById:self.activeId];
    return p ?: self.items.firstObject;
}

- (void)saveQuietly {
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:self.items.count];
    for (DDProfile *p in self.items) {
        [arr addObject:[p toDictionary]];
    }
    NSDictionary *root = @{
        @"schema": @1,
        @"activeProfileId": self.activeId ?: kDDDefaultProfileId,
        @"profiles": arr,
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:root options:NSJSONWritingPrettyPrinted error:nil];
    if (data) {
        [data writeToFile:[self storePath] atomically:YES];
    }
}

- (void)save {
    [self saveQuietly];
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:DDProfilesChangedNotification object:nil];
    });
}

- (void)selectProfileWithId:(NSString *)profileId {
    DDProfile *p = [self profileById:profileId];
    if (!p) return;
    self.activeId = p.profileId;
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [ud setObject:p.profileId forKey:DDPrefActiveProfileId];
    [ud setObject:p.versionId forKey:DDPrefSelectedVersion];
    [ud setObject:p.backend forKey:DDPrefBackend];
    [ud setObject:p.perfPreset forKey:DDPrefPerfPreset];
    DDEnsureGameDirLayout(p.gameDir);
    [self save];
}

- (NSString *)sanitizedNewIdFromName:(NSString *)name {
    NSCharacterSet *bad = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
    NSString *slug = [[name.lowercaseString componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"-"];
    while ([slug containsString:@"--"]) slug = [slug stringByReplacingOccurrencesOfString:@"--" withString:@"-"];
    slug = [slug stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-"]];
    if (slug.length > 24) slug = [slug substringToIndex:24];
    if (!slug.length || [slug isEqualToString:kDDDefaultProfileId]) slug = @"profile";
    NSString *suffix = [[NSUUID.UUID.UUIDString substringToIndex:6] lowercaseString];
    return [NSString stringWithFormat:@"%@-%@", slug, suffix];
}

- (DDProfile *)createProfileNamed:(NSString *)name
                        versionId:(NSString *)versionId
                          backend:(NSString *)backend
                       perfPreset:(NSString *)perfPreset {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) trimmed = [NSString stringWithFormat:@"Hồ sơ %lu", (unsigned long)(self.items.count + 1)];
    DDProfile *p = [[DDProfile alloc] init];
    p.profileId = [self sanitizedNewIdFromName:trimmed];
    p.name = trimmed;
    p.versionId = versionId.length ? versionId : @DD_DEFAULT_MC;
    p.backend = backend.length ? backend : @"vulkan";
    p.perfPreset = perfPreset.length ? perfPreset : @"balanced";
    p.iconSymbol = [p.versionId hasPrefix:@"fabric-"] ? @"sparkles" : @"shippingbox.fill";
    p.ramMB = 0;
    p.lastPlayedMs = 0;
    p.isDefault = NO;
    DDEnsureGameDirLayout(p.gameDir);
    [self.items addObject:p];
    [self selectProfileWithId:p.profileId];
    return p;
}

- (DDProfile *_Nullable)duplicateProfile:(DDProfile *)profile {
    if (!profile) return nil;
    NSString *copyName = [NSString stringWithFormat:@"%@ (Bản sao)", profile.name];
    DDProfile *dup = [self createProfileNamed:copyName
                                    versionId:profile.versionId
                                      backend:profile.backend
                                   perfPreset:profile.perfPreset];
    dup.ramMB = profile.ramMB;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *sub in @[ @"mods", @"config", @"options.txt" ]) {
        NSString *src = [profile.gameDir stringByAppendingPathComponent:sub];
        NSString *dst = [dup.gameDir stringByAppendingPathComponent:sub];
        if ([fm fileExistsAtPath:src]) {
            [fm removeItemAtPath:dst error:nil];
            [fm copyItemAtPath:src toPath:dst error:nil];
        }
    }
    [self save];
    return dup;
}

- (BOOL)deleteProfileWithId:(NSString *)profileId {
    DDProfile *p = [self profileById:profileId];
    if (!p || p.isDefault) return NO;
    NSString *dir = p.gameDir;
    [self.items removeObject:p];
    if ([dir hasPrefix:DDInstancesDir()]) {
        [NSFileManager.defaultManager removeItemAtPath:dir error:nil];
    }
    if ([self.activeId isEqualToString:profileId]) {
        [self selectProfileWithId:kDDDefaultProfileId];
    } else {
        [self save];
    }
    return YES;
}

- (void)touchLastPlayed:(DDProfile *)profile {
    if (!profile) return;
    profile.lastPlayedMs = NSDate.date.timeIntervalSince1970 * 1000.0;
    [self saveQuietly];
}

@end
