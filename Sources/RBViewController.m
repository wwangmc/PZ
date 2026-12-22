#import "RBViewController.h"
#import "RBSupport.h"
#import "RBRunner.h"
#import "RBAltSign.h"

@interface RBJSONEditor : UIViewController
@property(nonatomic, copy) NSString *fileName;
@property(nonatomic, strong) UITextView *textView;
@end
@implementation RBJSONEditor
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.fileName;
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    self.textView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.textView.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    self.textView.autocorrectionType = UITextAutocorrectionTypeNo;
    self.textView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.textView.smartQuotesType = UITextSmartQuotesTypeNo;
    self.textView.smartDashesType = UITextSmartDashesTypeNo;
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.textView];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[self.textView.topAnchor constraintEqualToAnchor:safe.topAnchor], [self.textView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor], [self.textView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12], [self.textView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12]]];
    self.textView.text = [NSString stringWithContentsOfFile:[RBDirectory() stringByAppendingPathComponent:self.fileName] encoding:NSUTF8StringEncoding error:nil];
}
- (void)save {
    NSError *error = nil;
    id value = [NSJSONSerialization JSONObjectWithData:[self.textView.text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:&error];
    BOOL array = [self.fileName isEqualToString:@"tasks.json"];
    if (value && ![value isKindOfClass:array ? NSArray.class : NSDictionary.class]) error = RBError(array ? @"任务必须为数组" : @"配置必须为对象");
    if (!error && !RBWriteJSON(value, [RBDirectory() stringByAppendingPathComponent:self.fileName], &error)) { if (!error) error = RBError(@"写入失败"); }
    if (error) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法保存" message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    } else [self.navigationController popViewControllerAnimated:YES];
}
@end

@interface RBViewController ()
@property(nonatomic, strong) RBRunner *runner;
@property(nonatomic, strong) UILabel *status;
@property(nonatomic, strong) UITextView *logView;
@property(nonatomic, strong) UIButton *startButton;
@property(nonatomic, strong) NSArray<UIButton *> *editButtons;
@end
@implementation RBViewController
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [button.heightAnchor constraintEqualToConstant:44].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)viewDidLoad {
    [super viewDidLoad]; RBPrepareFiles();
    self.title = @"收据任务";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.status = [UILabel new]; self.status.numberOfLines = 0;
    self.status.font = [UIFont systemFontOfSize:14];
    self.startButton = [self button:@"开始" action:@selector(toggle)];
    UIButton *config = [self button:@"填写接口配置" action:@selector(editConfig)];
    UIButton *tasks = [self button:@"填写任务" action:@selector(editTasks)];
    UIButton *anisette = [self button:@"填写认证数据" action:@selector(editAnisette)];
    self.editButtons = @[config, tasks, anisette];
    UIButton *share = [self button:@"导出本地结果" action:@selector(exportResults)];
    self.logView = [UITextView new]; self.logView.editable = NO;
    self.logView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.status, self.startButton, config, tasks, anisette, share, self.logView]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 6; stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12], [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16], [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16], [stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8]]];
    [self.logView setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisVertical];
    self.runner = [RBRunner new];
    __weak RBViewController *weakSelf = self;
    self.runner.onLog = ^(NSString *message) { [weakSelf append:message]; };
    self.runner.onFinish = ^{ [weakSelf.startButton setTitle:@"开始" forState:UIControlStateNormal]; for (UIButton *b in weakSelf.editButtons) b.enabled = YES; [weakSelf refresh]; };
    [self append:[@"配置与结果目录：" stringByAppendingString:RBDirectory()]];
    [self append:@"默认预览模式；真实模式需有效会话、最新认证数据和兼容的 OpenSSL 框架。"];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refresh]; }
- (void)refresh {
    NSDictionary *config = RBReadJSON(@"config.json", nil);
    NSString *mode = [config isKindOfClass:NSDictionary.class] ? RBString(config[@"mode"]) : @"配置无效";
    self.status.text = [NSString stringWithFormat:@"模式：%@\n%@", mode, [RBAltSign dependencyStatus]];
}
- (void)append:(NSString *)message {
    NSString *text = [NSString stringWithFormat:@"%@%@\n", self.logView.text ?: @"", message];
    if (text.length > 18000) text = [text substringFromIndex:text.length - 18000];
    self.logView.text = text;
    [self.logView scrollRangeToVisible:NSMakeRange(text.length, 0)];
}
- (void)toggle {
    if (self.runner.running) { [self.runner stop]; return; }
    // Deliberate user start: configuration alone never sends requests.
    [self.startButton setTitle:@"停止" forState:UIControlStateNormal];
    for (UIButton *b in self.editButtons) b.enabled = NO;
    [self.runner start];
}
- (void)edit:(NSString *)file {
    if (self.runner.running) return;
    RBJSONEditor *editor = [RBJSONEditor new]; editor.fileName = file;
    [self.navigationController pushViewController:editor animated:YES];
}
- (void)editConfig { [self edit:@"config.json"]; }
- (void)editTasks { [self edit:@"tasks.json"]; }
- (void)editAnisette { [self edit:@"anisette.json"]; }
- (void)exportResults {
    NSString *dir = [RBDirectory() stringByAppendingPathComponent:@"results"];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]) {
        if (![name.pathExtension isEqualToString:@"json"]) continue;
        NSData *bytes = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:name]];
        id value = bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil] : nil;
        if (value) [items addObject:value];
    }
    if (!items.count) { [self append:@"还没有本地结果"]; return; }
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ReceiptBatch-results.json"];
    NSError *error = nil;
    if (!RBWriteJSON(items, file, &error)) { [self append:@"导出失败"]; return; }
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:file]] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}
@end
