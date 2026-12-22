#import <Foundation/Foundation.h>

@interface RBRunner : NSObject
@property(atomic, readonly) BOOL running;
@property(nonatomic, copy) void (^onLog)(NSString *message);
@property(nonatomic, copy) void (^onFinish)(void);
- (void)start;
- (void)stop;
@end
