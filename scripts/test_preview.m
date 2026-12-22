#import <Foundation/Foundation.h>
#import "RBSupport.h"
#import "RBRunner.h"

static void check(BOOL ok, NSString *message) {
    if (!ok) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
}
static void runOnce(RBRunner *runner) {
    __block BOOL done = NO;
    runner.onFinish = ^{ done = YES; };
    [runner start];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!done && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    check(done && !runner.running, @"queue must finish");
}
int main(void) {
    @autoreleasepool {
        RBPrepareFiles();
        NSError *error = nil;
        // The configured servers deliberately point at an unreachable destination.
        // Preview must ignore all endpoints and must not require AltSign/OpenSSL.
        NSDictionary *config = @{@"mode":@"preview", @"taskURL":@"https://127.0.0.1:1/task", @"resultURL":@"https://127.0.0.1:1/result", @"authenticationURL":@"https://127.0.0.1:1/auth", @"maxTasks":@10};
        check(RBWriteJSON(config, [RBDirectory() stringByAppendingPathComponent:@"config.json"], &error), @"save config");
        NSArray *tasks = @[@{@"taskId":@"one", @"appId":@"DEMO"}, @{@"taskId":@"one", @"appId":@"DEMO"}, @{@"taskId":@"two", @"appId":@"DEMO"}];
        check(RBWriteJSON(tasks, [RBDirectory() stringByAppendingPathComponent:@"tasks.json"], &error), @"save tasks");
        RBRunner *runner = [RBRunner new];
        runner.onLog = ^(NSString *message) { printf("%s\n", message.UTF8String); };
        runOnce(runner);
        NSString *resultDir = [RBDirectory() stringByAppendingPathComponent:@"results"];
        NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:resultDir error:&error];
        check(files.count == 2, @"duplicate task must be skipped, two results expected");
        for (NSString *file in files) {
            NSData *bytes = [NSData dataWithContentsOfFile:[resultDir stringByAppendingPathComponent:file]];
            NSDictionary *result = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:&error];
            check([result[@"preview"] boolValue] && [result[@"status"] isEqualToString:@"preview"], @"preview result must be explicitly labelled");
            check([result[@"receipt"] isEqualToString:@"PREVIEW_ONLY_NOT_AN_APP_STORE_RECEIPT"], @"preview must not claim a real receipt");
            check(!result[@"password"] && !result[@"authToken"], @"result must not contain credentials");
        }
        check([[NSFileManager.defaultManager contentsOfDirectoryAtPath:[RBDirectory() stringByAppendingPathComponent:@"pending"] error:nil] count] == 0, @"preview must not create upload records");
        check(RBWriteJSON(@{@"mode":@"invalid"}, [RBDirectory() stringByAppendingPathComponent:@"config.json"], &error), @"save invalid config");
        runOnce(runner);
        check([[NSFileManager.defaultManager contentsOfDirectoryAtPath:resultDir error:nil] count] == 2, @"invalid mode must not process new tasks");
        puts("PASS: preview isolation, deduplication, result labels, no pending uploads, invalid config handling");
    }
    return 0;
}
