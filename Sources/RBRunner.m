#import "RBRunner.h"
#import "RBSupport.h"
#import "RBAltSign.h"

@interface RBRunner ()
@property(atomic, readwrite) BOOL running;
@property(atomic) BOOL cancelled;
@property(atomic, strong) RBHTTP *http;
@end

@implementation RBRunner
- (void)log:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.onLog) self.onLog(message); });
}
- (BOOL)pause:(double)seconds {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:MAX(1, MIN(300, seconds))];
    while (!self.cancelled && end.timeIntervalSinceNow > 0) [NSThread sleepForTimeInterval:0.1];
    return !self.cancelled;
}
- (void)stop {
    self.cancelled = YES;
    [self.http cancel];
    [self log:@"正在停止；AltSign 已开始的操作结束后退出"];
}
- (NSDictionary *)dictionary:(id)value key:(NSString *)key {
    if (![value isKindOfClass:NSDictionary.class]) return nil;
    return [value[key] isKindOfClass:NSDictionary.class] ? value[key] : value;
}
- (NSDictionary *)anisetteForTask:(NSDictionary *)task config:(NSDictionary *)config error:(NSError **)error {
    NSDictionary *result;
    NSString *url = RBString(config[@"anisetteURL"]);
    if (url.length) {
        // Provider receives identifiers, never the task password or account session.
        result = [self dictionary:[self.http requestURL:url method:@"POST" body:@{@"taskId":RBString(task[@"taskId"]), @"appId":RBString(task[@"appId"]), @"country":RBString(task[@"country"])} error:error] key:@"data"];
    } else if ([task[@"anisette"] isKindOfClass:NSDictionary.class]) {
        result = task[@"anisette"];
    } else {
        result = RBReadJSON(@"anisette.json", error);
    }
    if (![result isKindOfClass:NSDictionary.class] || !result.count) {
        if (error && !*error) *error = RBError(@"请填写 anisetteURL 或 anisette.json；本工程不生成虚假认证数据"); return nil;
    }
    NSTimeInterval issued = [result[@"generatedAt"] doubleValue];
    double maxAge = MAX(1, MIN(300, [config[@"anisetteMaxAgeSeconds"] doubleValue]));
    double age = NSDate.date.timeIntervalSince1970 - issued;
    if (issued <= 0 || age < -30 || age > maxAge) {
        if (error) *error = RBError(@"认证数据已过期或缺少 generatedAt，请刷新数据提供器"); return nil;
    }
    return result;
}
- (NSDictionary *)sessionForTask:(NSDictionary *)task anisette:(NSDictionary *)anisette config:(NSDictionary *)config error:(NSError **)error {
    if ([task[@"session"] isKindOfClass:NSDictionary.class]) return task[@"session"];
    NSString *url = RBString(config[@"authenticationURL"]);
    if (!url.length) { if (error) *error = RBError(@"请填写 authenticationURL，或为任务提供 session"); return nil; }
    NSString *username = RBString(task[@"username"]), *password = RBString(task[@"password"]);
    if (!username.length || !password.length) { if (error) *error = RBError(@"登录任务缺少 username/password"); return nil; }
    return [self dictionary:[self.http requestURL:url method:@"POST" body:@{@"username":username, @"password":password, @"country":RBString(task[@"country"]), @"anisette":anisette} error:error] key:@"session"];
}
- (BOOL)uploadPending:(NSString *)path config:(NSDictionary *)config {
    NSString *url = RBString(config[@"resultURL"]);
    if (!url.length || self.cancelled) return NO;
    NSError *error = nil;
    NSData *bytes = [NSData dataWithContentsOfFile:path];
    id body = bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:0 error:&error] : nil;
    if (![body isKindOfClass:NSDictionary.class]) return NO;
    if (![self.http requestURL:url method:@"POST" body:body error:&error]) {
        [self log:@"回传失败，结果保留在待上传队列，下次运行重试"];
        return NO;
    }
    if (![[NSFileManager defaultManager] removeItemAtPath:path error:&error]) {
        [self log:@"已回传但未能移除待上传记录；后台应按 resultId 去重"];
    } else [self log:@"结果已回传"];
    return YES;
}
- (void)retryPending:(NSDictionary *)config {
    if (!RBString(config[@"resultURL"]).length) return;
    NSString *dir = [RBDirectory() stringByAppendingPathComponent:@"pending"];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]) {
        if (self.cancelled) return;
        if ([name.pathExtension isEqualToString:@"json"]) [self uploadPending:[dir stringByAppendingPathComponent:name] config:config];
    }
}
- (BOOL)saveResult:(NSDictionary *)result config:(NSDictionary *)config preview:(BOOL)preview {
    NSString *name = [RBString(result[@"resultId"]) stringByAppendingString:@".json"];
    NSError *error = nil;
    if (!RBWriteJSON(result, [[RBDirectory() stringByAppendingPathComponent:@"results"] stringByAppendingPathComponent:name], &error)) {
        [self log:@"结果保存失败，队列停止；请检查存储空间"];
        return NO;
    }
    if (!preview && RBString(config[@"resultURL"]).length) {
        NSString *path = [[RBDirectory() stringByAppendingPathComponent:@"pending"] stringByAppendingPathComponent:name];
        if (!RBWriteJSON(result, path, &error)) { [self log:@"待上传记录保存失败，队列停止；本地结果仍在 results 中"]; return NO; }
        [self uploadPending:path config:config];
    }
    return YES;
}
- (void)run {
    NSError *error = nil;
    NSDictionary *config = RBReadJSON(@"config.json", &error);
    if (![config isKindOfClass:NSDictionary.class]) { [self log:@"config.json 必须是 JSON 对象"]; return; }
    NSString *mode = RBString(config[@"mode"]);
    if (![@[@"preview", @"live"] containsObject:mode]) { [self log:@"mode 只能为 preview 或 live"]; return; }
    BOOL preview = [mode isEqualToString:@"preview"];
    NSString *taskURL = RBString(config[@"taskURL"]);
    // Preview never contacts configured services or loads the sample library.
    BOOL remote = !preview && taskURL.length > 0;
    id localTasks = remote ? nil : RBReadJSON(@"tasks.json", &error);
    if (!remote && ![localTasks isKindOfClass:NSArray.class]) { [self log:@"tasks.json 必须是 JSON 数组"]; return; }
    RBAltSign *bridge = [RBAltSign new];
    if (!preview && ![bridge loadWithError:&error]) { [self log:error.localizedDescription]; return; }
    self.http = [[RBHTTP alloc] initWithConfig:config];
    __weak RBRunner *weakSelf = self;
    self.http.isCancelled = ^BOOL { return weakSelf.cancelled; };
    [self log:preview ? @"预览模式：仅模拟队列并保存示例结果，不发送请求" : @"真实模式：开始处理配置中的任务"];
    if (!preview) [self retryPending:config];
    NSMutableSet *seen = [NSMutableSet set];
    NSUInteger index = 0, completed = 0, succeeded = 0;
    NSInteger limit = MAX(0, [config[@"maxTasks"] integerValue]);
    while (!self.cancelled && (!limit || completed < (NSUInteger)limit)) {
        @autoreleasepool {
            error = nil;
            NSDictionary *task;
            if (remote) {
                id response = [self.http requestURL:taskURL method:@"GET" body:nil error:&error];
                if (error) { if (!self.cancelled) [self log:error.localizedDescription]; [self pause:[config[@"pollIntervalSeconds"] doubleValue]]; continue; }
                if ([response isKindOfClass:NSDictionary.class] && [response[@"data"] isKindOfClass:NSDictionary.class]) task = response[@"data"];
                else if ([response isKindOfClass:NSDictionary.class] && response[@"taskId"]) task = response;
                if (!task) { [self pause:[config[@"pollIntervalSeconds"] doubleValue]]; continue; }
            } else {
                if (index >= [localTasks count]) break;
                id value = localTasks[index++];
                if (![value isKindOfClass:NSDictionary.class]) { [self log:@"忽略非对象任务"]; continue; }
                task = value;
            }
            NSString *taskId = RBString(task[@"taskId"]), *appId = RBString(task[@"appId"]);
            if (!taskId.length || !appId.length) { [self log:@"任务缺少 taskId/appId"]; if (remote) [self pause:5]; continue; }
            if ([seen containsObject:taskId]) { if (remote) [self pause:5]; else [self log:@"忽略重复 taskId"]; continue; }
            [seen addObject:taskId];
            [self log:[NSString stringWithFormat:@"处理任务 %lu", (unsigned long)(completed + 1)]];
            NSMutableDictionary *result = [@{@"resultId":NSUUID.UUID.UUIDString, @"taskId":taskId, @"appId":appId, @"createdAt":@((long long)NSDate.date.timeIntervalSince1970), @"preview":@(preview)} mutableCopy];
            if (preview) {
                result[@"status"] = @"preview";
                result[@"receipt"] = @"PREVIEW_ONLY_NOT_AN_APP_STORE_RECEIPT";
                succeeded++;
            } else {
                NSCharacterSet *nonDigits = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
                if ([appId rangeOfCharacterFromSet:nonDigits].location != NSNotFound) error = RBError(@"真实模式 appId 必须为商店数字 ID");
                NSDictionary *anisette = error ? nil : [self anisetteForTask:task config:config error:&error];
                NSDictionary *session = anisette ? [self sessionForTask:task anisette:anisette config:config error:&error] : nil;
                NSString *receipt = nil;
                if (self.cancelled) break;
                if (session) receipt = [bridge receiptForApp:appId session:session anisette:anisette retries:[config[@"maxReceiptRetries"] integerValue] error:&error];
                if (receipt) { result[@"status"] = @"success"; result[@"receipt"] = receipt; succeeded++; }
                else { result[@"status"] = @"failed"; result[@"error"] = error ? error.localizedDescription : @"会话响应格式不正确"; }
                // A stop during AltSign still preserves the completed receipt before exiting.
            }
            if (![self saveResult:result config:config preview:preview]) break;
            completed++;
            [self log:preview ? @"示例结果已保存" : ([result[@"status"] isEqualToString:@"success"] ? @"收据已保存" : RBString(result[@"error"]))];
        }
    }
    [self log:[NSString stringWithFormat:@"本次结束：完成 %lu，%@ %lu", (unsigned long)completed, preview ? @"预览成功" : @"获取成功", (unsigned long)succeeded]];
}
- (void)start {
    if (self.running) return;
    self.running = YES; self.cancelled = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @try { [self run]; }
        @catch (NSException *e) { (void)e; [self log:@"处理异常，任务队列已停止；请检查配置类型"]; }
        [self.http cancel];
        self.http = nil;
        dispatch_async(dispatch_get_main_queue(), ^{ self.running = NO; if (self.onFinish) self.onFinish(); });
    });
}
@end
