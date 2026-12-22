#import <Foundation/Foundation.h>

@interface RBAltSign : NSObject
+ (NSString *)dependencyStatus;
- (BOOL)loadWithError:(NSError **)error;
- (NSString *)receiptForApp:(NSString *)appId session:(NSDictionary *)session
                  anisette:(NSDictionary *)anisette retries:(NSInteger)retries error:(NSError **)error;
@end
