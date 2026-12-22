#import "RBSupport.h"

NSString *RBDirectory(void) {
#ifdef RB_TEST_BUILD
    NSString *testRoot = NSProcessInfo.processInfo.environment[@"RB_TEST_ROOT"];
    if (testRoot.length) {
        [[NSFileManager defaultManager] createDirectoryAtPath:testRoot withIntermediateDirectories:YES attributes:nil error:nil];
        return testRoot;
    }
#endif
    NSString *base = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *path = [base stringByAppendingPathComponent:@"ReceiptBatch"];
    [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    return path;
}
NSString *RBString(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return @"";
}
NSError *RBError(NSString *message) {
    return [NSError errorWithDomain:@"ReceiptBatch" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}
id RBReadJSON(NSString *name, NSError **error) {
    NSData *data = [NSData dataWithContentsOfFile:[RBDirectory() stringByAppendingPathComponent:name] options:0 error:error];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:error] : nil;
}
BOOL RBWriteJSON(id value, NSString *path, NSError **error) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:NSJSONWritingPrettyPrinted error:error];
    if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:error]) return NO;
    return [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:path error:error];
}
void RBPrepareFiles(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *name in @[@"config", @"tasks", @"anisette"]) {
        NSString *target = [RBDirectory() stringByAppendingPathComponent:[name stringByAppendingString:@".json"]];
        if (![fm fileExistsAtPath:target]) {
            NSString *source = [NSBundle.mainBundle pathForResource:name ofType:@"json"];
            if (source) {
                [fm copyItemAtPath:source toPath:target error:nil];
                [fm setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:target error:nil];
            }
        }
    }
    for (NSString *name in @[@"results", @"pending"]) {
        [fm createDirectoryAtPath:[RBDirectory() stringByAppendingPathComponent:name] withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
    }
}

@implementation RBHTTP
- (instancetype)initWithConfig:(NSDictionary *)config {
    if ((self = [super init])) {
        _config = [config copy];
        NSURLSessionConfiguration *sc = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        NSTimeInterval timeout = MAX(1, MIN(120, [config[@"requestTimeoutSeconds"] doubleValue]));
        sc.timeoutIntervalForRequest = timeout;
        sc.timeoutIntervalForResource = timeout;
        _session = [NSURLSession sessionWithConfiguration:sc delegate:self delegateQueue:nil];
    }
    return self;
}
- (id)requestURL:(NSString *)url method:(NSString *)method body:(id)body error:(NSError **)error {
    if (self.isCancelled && self.isCancelled()) { if (error) *error = RBError(@"任务已停止"); return nil; }
    NSURLComponents *components = [NSURLComponents componentsWithString:url];
    NSURL *address = components.URL;
    BOOL loopback = [@[@"127.0.0.1", @"localhost", @"::1"] containsObject:components.host.lowercaseString];
    if (!address || !components.host.length || components.user.length || components.password.length ||
        (![[components.scheme lowercaseString] isEqualToString:@"https"] &&
         !(loopback && [[components.scheme lowercaseString] isEqualToString:@"http"]))) {
        if (error) *error = RBError(@"接口地址必须为 HTTPS；本机回环服务可用 HTTP");
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:address];
    request.HTTPMethod = method;
    // Each endpoint may belong to a separate service. Never attach backend credentials to the provider/auth service.
    BOOL backend = [url isEqualToString:RBString(self.config[@"taskURL"])] || [url isEqualToString:RBString(self.config[@"resultURL"])];
    if (backend && RBString(self.config[@"backendBearerToken"]).length) {
        [request setValue:[@"Bearer " stringByAppendingString:RBString(self.config[@"backendBearerToken"])] forHTTPHeaderField:@"Authorization"];
    }
    if (body) {
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:error];
        if (!request.HTTPBody) return nil;
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSData *data;
    __block NSError *failure;
    __block NSInteger status;
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request completionHandler:^(NSData *d, NSURLResponse *response, NSError *e) {
        data = d; failure = e;
        status = [(NSHTTPURLResponse *)response statusCode];
        dispatch_semaphore_signal(semaphore);
    }];
    [task resume];
    NSTimeInterval timeout = MAX(1, MIN(120, [self.config[@"requestTimeoutSeconds"] doubleValue])) + 2;
    if (dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, timeout * NSEC_PER_SEC))) {
        [task cancel]; if (error) *error = RBError(@"网络请求超时"); return nil;
    }
    if (failure) { if (error) *error = RBError(@"网络请求失败，请检查接口和连接"); return nil; }
    if (status < 200 || status >= 300) { if (error) *error = RBError([NSString stringWithFormat:@"接口返回 HTTP %ld", (long)status]); return nil; }
    if (!data.length) return @{};
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
}
- (void)cancel { [self.session invalidateAndCancel]; }
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    (void)session; (void)response;
    NSURL *source = task.originalRequest.URL, *target = request.URL;
    BOOL sameOrigin = [source.scheme.lowercaseString isEqual:target.scheme.lowercaseString] &&
                      [source.host.lowercaseString isEqual:target.host.lowercaseString] &&
                      ((source.port == nil && target.port == nil) || [source.port isEqual:target.port]);
    // Do not forward passwords or bearer tokens to a redirect on another origin.
    completionHandler(sameOrigin ? request : nil);
}
@end
