#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface SSAccount : NSObject
- (BOOL)isActive;
- (void)setActive:(BOOL)active;
- (BOOL)isLocalAccount;
- (NSString *)firstName;
- (NSString *)lastName;
- (NSString *)accountName;
- (NSString *)storeFrontIdentifier;
@end

@interface SSAccountStore : NSObject
+ (instancetype)defaultStore;
- (NSArray<SSAccount *> *)accounts;
- (BOOL)saveAccount:(SSAccount *)account verifyCredentials:(BOOL)verify error:(NSError **)error;
- (void)removeAccount:(SSAccount *)account error:(NSError **)error;
@end

@interface SSDevice : NSObject
+ (instancetype)currentDevice;
- (void)reloadStoreFrontIdentifier;
@end

@interface SKUIApplicationController : NSObject
- (void)_resetUserInterfaceAfterStoreFrontChange;
@end

@interface SKUIClientContext : NSObject
+ (instancetype)defaultContext;
- (SKUIApplicationController *)applicationController;
@end

static NSString *SSRegionForAccount(SSAccount *account) {
    static NSDictionary<NSString *, NSString *> *map;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            @"143465": @"中国大陆 (CN)",
            @"143441": @"美国 (US)",
            @"143462": @"日本 (JP)",
            @"143463": @"中国香港 (HK)",
            @"143470": @"中国台湾 (TW)",
            @"143515": @"中国澳门 (MO)",
            @"143444": @"英国 (UK)",
            @"143464": @"新加坡 (SG)",
            @"143466": @"韩国 (KR)",
            @"143455": @"加拿大 (CA)",
            @"143460": @"澳大利亚 (AU)",
            @"143443": @"德国 (DE)",
            @"143442": @"法国 (FR)",
            @"143480": @"土耳其 (TR)",
            @"143467": @"印度 (IN)",
            @"143473": @"马来西亚 (MY)",
            @"143475": @"泰国 (TH)",
            @"143471": @"越南 (VN)",
            @"143474": @"菲律宾 (PH)",
            @"143476": @"印度尼西亚 (ID)",
            @"143450": @"意大利 (IT)",
            @"143454": @"西班牙 (ES)",
            @"143452": @"荷兰 (NL)",
            @"143459": @"瑞士 (CH)",
            @"143456": @"瑞典 (SE)",
            @"143461": @"新西兰 (NZ)",
            @"143469": @"俄罗斯 (RU)",
            @"143503": @"巴西 (BR)",
            @"143468": @"墨西哥 (MX)",
            @"143505": @"阿根廷 (AR)",
            @"143561": @"尼日利亚 (NG)",
            @"143481": @"阿联酋 (AE)",
            @"143479": @"沙特阿拉伯 (SA)",
            @"143491": @"以色列 (IL)",
            @"143478": @"波兰 (PL)",
            @"143492": @"乌克兰 (UA)",
            @"143472": @"南非 (ZA)"
        };
    });
    NSString *front = [account storeFrontIdentifier];
    NSString *code = [[front componentsSeparatedByString:@","].firstObject componentsSeparatedByString:@"-"].firstObject;
    return map[code] ?: (code.length ? [NSString stringWithFormat:@"地区 [%@]", code] : @"未知地区");
}

@interface SSAccountsViewController : UITableViewController
@property (nonatomic, strong) NSMutableArray<SSAccount *> *accounts;
@end

@implementation SSAccountsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"切换账号";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self
        action:@selector(ss_close)];
    self.navigationItem.rightBarButtonItem = self.editButtonItem;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"SSCell"];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSArray<SSAccount *> *raw = [[objc_getClass("SSAccountStore") defaultStore] accounts];
    NSMutableArray<SSAccount *> *filtered = [NSMutableArray arrayWithCapacity:raw.count];
    for (SSAccount *acc in raw) {
        if (![acc isLocalAccount]) {
            [filtered addObject:acc];
        }
    }
    self.accounts = filtered;
    [self.tableView reloadData];
}

- (void)ss_close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.accounts.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"SSCell" forIndexPath:indexPath];
    SSAccount *acc = self.accounts[indexPath.row];
    UIListContentConfiguration *cfg = [UIListContentConfiguration subtitleCellConfiguration];
    NSString *region = SSRegionForAccount(acc);
    if (acc.firstName.length) {
        cfg.text = [NSString stringWithFormat:@"%@ %@", acc.firstName, acc.lastName ?: @""];
        cfg.secondaryText = [NSString stringWithFormat:@"%@ · %@", acc.accountName, region];
    } else {
        cfg.text = acc.accountName;
        cfg.secondaryText = region;
    }
    cfg.secondaryTextProperties.color = [UIColor secondaryLabelColor];
    cell.contentConfiguration = cfg;
    cell.accessoryType = acc.isActive ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SSAccount *acc = self.accounts[indexPath.row];
    [acc setActive:YES];
    [[objc_getClass("SSAccountStore") defaultStore] saveAccount:acc verifyCredentials:NO error:nil];
    [[objc_getClass("SSDevice") currentDevice] reloadStoreFrontIdentifier];
    id ctx = [objc_getClass("SKUIClientContext") defaultContext];
    if ([ctx respondsToSelector:@selector(applicationController)]) {
        id appCtrl = [ctx applicationController];
        if ([appCtrl respondsToSelector:@selector(_resetUserInterfaceAfterStoreFrontChange)]) {
            [appCtrl _resetUserInterfaceAfterStoreFrontChange];
        }
    }
    [self ss_close];
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return (tableView.editing && !self.accounts[indexPath.row].isActive)
        ? UITableViewCellEditingStyleDelete
        : UITableViewCellEditingStyleNone;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    SSAccount *acc = self.accounts[indexPath.row];
    if (!acc.isActive) {
        [[objc_getClass("SSAccountStore") defaultStore] removeAccount:acc error:nil];
        [self.accounts removeObjectAtIndex:indexPath.row];
        [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
    }
}

@end

@interface AppStoreAccountViewController : UIViewController
@end

%hook AppStoreAccountViewController

- (void)viewDidLoad {
    %orig;
    UIBarButtonItem *btn = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"person.2.circle"]
        style:UIBarButtonItemStylePlain
        target:self
        action:@selector(ss_openSwitcher)];

    UIViewController *vc = (UIViewController *)self;
    UIBarButtonItem *existing = vc.navigationItem.leftBarButtonItem;
    if (existing) {
        vc.navigationItem.leftBarButtonItems = @[existing, btn];
    } else {
        vc.navigationItem.leftBarButtonItem = btn;
    }
}

%new
- (void)ss_openSwitcher {
    SSAccountsViewController *vc = [[SSAccountsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    if (sheet) {
        sheet.detents = @[
            [UISheetPresentationControllerDetent mediumDetent],
            [UISheetPresentationControllerDetent largeDetent]
        ];
        sheet.prefersGrabberVisible = YES;
    }
    [self presentViewController:nav animated:YES completion:nil];
}

%end

%ctor {
    Class accountVC = objc_getClass("AppStore.AccountViewController");
    if (accountVC) {
        %init(AppStoreAccountViewController = accountVC);
    }
}
