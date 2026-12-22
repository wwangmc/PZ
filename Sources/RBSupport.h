#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
NSString *RBDirectory(void);
NSString *RBString(id _Nullable value);
NSError *RBError(NSString *message);
id _Nullable RBReadJSON(NSString *name, NSError **error);
BOOL RBWriteJSON(id value, NSString *path, NSError **error);
void RBPrepareFiles(void);

@interface RBHTTP : NSObject <NSURLSessionTaskDelegate>
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, copy) NSDictionary *config;
@property(nonatomic, copy, nullable) BOOL (^isCancelled)(void);
- (instancetype)initWithConfig:(NSDictionary *)config;
- (nullable id)requestURL:(NSString *)url method:(NSString *)method
                    body:(nullable id)body error:(NSError **)error;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
