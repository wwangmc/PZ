#import "RBAltSign.h"
#import "RBSupport.h"
#import <dlfcn.h>

// Minimal ABI recovered from this particular AltSign sample. No link-time dependency on AltSign/OpenSSL.
@interface NSObject (RBAltSignABI)
+ (id)sharedAPI;
- (id)initWithDSID:(NSString *)dsid authToken:(NSString *)token cookie:(NSString *)cookie anisetteData:(id)anisette;
- (id)getReceiptRequestWithAppId:(NSString *)appId session:(id)session maxRetries:(NSInteger)retries;
@end

@implementation RBAltSign
+ (NSString *)dependencyStatus {
    NSString *frameworks = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks"];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:[frameworks stringByAppendingPathComponent:@"AltSign.framework/AltSign"]]) return @"缺少 AltSign.framework/AltSign";
    if (![fm fileExistsAtPath:[frameworks stringByAppendingPathComponent:@"openssl.framework/openssl"]]) return @"缺少 openssl.framework/openssl；可使用预览模式";
    return @"框架文件已就绪；实际兼容性在加载时检查";
}
- (BOOL)loadWithError:(NSError **)error {
    NSString *status = [RBAltSign dependencyStatus];
    if ([status hasPrefix:@"缺少"]) { if (error) *error = RBError(status); return NO; }
    static void *handle = NULL;
    if (!handle) {
        NSString *path = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/AltSign.framework/AltSign"];
        handle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            const char *reason = dlerror();
            if (error) *error = RBError([NSString stringWithFormat:@"AltSign 加载失败：%s", reason ?: "unknown"]);
            return NO;
        }
    }
    if (!NSClassFromString(@"ALTAppleAPI") || !NSClassFromString(@"ALTAnisetteData") || !NSClassFromString(@"ALTAppleAPISession")) {
        if (error) *error = RBError(@"AltSign 类不匹配，请使用此工程附带的版本"); return NO;
    }
    return YES;
}
- (NSString *)receiptForApp:(NSString *)appId session:(NSDictionary *)session anisette:(NSDictionary *)data retries:(NSInteger)retries error:(NSError **)error {
    if (![self loadWithError:error]) return nil;
    @try {
        // Validate before constructing the sample's non-null request dictionaries.
        NSArray *required = @[@"machineID", @"oneTimePassword", @"localUserID", @"kbsync", @"amd", @"amdm", @"amd2", @"amdm2", @"idfa", @"idfv", @"osVer", @"deviceUniqueIdentifier", @"deviceRealGuid", @"deviceSerialNumber", @"deviceDescription", @"deviceType", @"appstoreFront"];
        for (NSString *key in required) {
            if (!RBString(data[key]).length) { if (error) *error = RBError([@"认证数据缺少字段：" stringByAppendingString:key]); return nil; }
        }
        for (NSString *key in @[@"dsid", @"authToken", @"cookie"]) {
            if (!RBString(session[key]).length) { if (error) *error = RBError([@"会话缺少字段：" stringByAppendingString:key]); return nil; }
        }
        id anisette = [[NSClassFromString(@"ALTAnisetteData") alloc] init];
        for (NSString *key in required) [anisette setValue:RBString(data[key]) forKey:key];
        [anisette setValue:RBString(session[@"dsid"]) forKey:@"dsid"];
        [anisette setValue:RBString(session[@"adsid"]) forKey:@"adsid"];
        if (![data[@"routingInfo"] isKindOfClass:NSNumber.class]) {
            if (error) *error = RBError(@"认证数据 routingInfo 必须为数字"); return nil;
        }
        [anisette setValue:data[@"routingInfo"] forKey:@"routingInfo"];
        [anisette setValue:NSDate.date forKey:@"date"];
        [anisette setValue:[NSLocale localeWithLocaleIdentifier:RBString(data[@"locale"]).length ? RBString(data[@"locale"]) : @"en_US"] forKey:@"locale"];
        NSTimeZone *zone = [NSTimeZone timeZoneWithName:RBString(data[@"timeZone"])];
        [anisette setValue:zone ?: NSTimeZone.localTimeZone forKey:@"timeZone"];
        id accountSession = [[NSClassFromString(@"ALTAppleAPISession") alloc] initWithDSID:RBString(session[@"dsid"]) authToken:RBString(session[@"authToken"]) cookie:RBString(session[@"cookie"]) anisetteData:anisette];
        id api = [NSClassFromString(@"ALTAppleAPI") sharedAPI];
        if (![api respondsToSelector:@selector(getReceiptRequestWithAppId:session:maxRetries:)]) {
            if (error) *error = RBError(@"AltSign 收据接口不匹配"); return nil;
        }
        id result = [api getReceiptRequestWithAppId:appId session:accountSession maxRetries:MAX(1, MIN(5, retries))];
        if (![result isKindOfClass:NSString.class] || [result length] <= 100) {
            // Do not show upstream responses: the binary may include credentials in descriptions.
            if (error) *error = RBError(@"AltSign 未返回收据；检查会话、商店区域及认证数据"); return nil;
        }
        NSData *decoded = [[NSData alloc] initWithBase64EncodedString:result options:0];
        if (!decoded.length) { if (error) *error = RBError(@"返回内容不是有效 Base64 收据"); return nil; }
        return result;
    } @catch (NSException *exception) {
        (void)exception;
        if (error) *error = RBError(@"AltSign 调用异常；检查库版本和输入字段"); return nil;
    }
}
@end
