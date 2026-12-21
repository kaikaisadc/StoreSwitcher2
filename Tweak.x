#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>

static const NSInteger kSSSwitcherButtonTag = 0x535332;

#pragma mark - Private API Declarations

@interface SS_AMSBinaryPromise : NSObject
- (void)addFinishBlock:(void (^)(BOOL success, NSError *error))finishBlock;
@end

@interface SS_AMSPromise : NSObject
- (void)addFinishBlock:(void (^)(id result, NSError *error))finishBlock;
@end

@interface SS_AMSAuthenticateOptions : NSObject
@property (nonatomic, assign) NSUInteger authenticationType;
@property (nonatomic, assign) BOOL canMakeAccountActive;
@property (nonatomic, assign) BOOL allowServerDialogs;
@property (nonatomic, assign) BOOL ephemeral;
@end

@interface SS_AMSUIAuthenticateTask : NSObject
- (instancetype)initWithAccount:(id)account presentingViewController:(UIViewController *)presentingViewController options:(SS_AMSAuthenticateOptions *)options;
- (SS_AMSPromise *)performAuthentication;
@end

@interface SS_ACAccount : NSObject
- (NSString *)identifier;
- (NSString *)username;
- (BOOL)isActive;
- (void)setActive:(BOOL)active;
- (BOOL)ams_isLocalAccount;
- (NSString *)ams_firstName;
- (NSString *)ams_lastName;
- (NSString *)ams_storefront;
@end

@interface SS_ACAccountStore : NSObject
+ (SS_ACAccountStore *)ams_sharedAccountStore;
- (NSArray<SS_ACAccount *> *)ams_iTunesAccounts;
- (SS_ACAccount *)ams_activeiTunesAccount;
- (SS_AMSBinaryPromise *)ams_saveAccount:(SS_ACAccount *)account verifyCredentials:(BOOL)verify;
- (void)saveAccount:(SS_ACAccount *)account withCompletionHandler:(void (^)(BOOL success, NSError *error))completionHandler;
- (void)removeAccount:(SS_ACAccount *)account withCompletionHandler:(void (^)(BOOL success, NSError *error))completionHandler;
@end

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

#pragma mark - Framework Loading & Region Mapping

static void SSLoadPrivateFrameworks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dlopen("/System/Library/Frameworks/Accounts.framework/Accounts", RTLD_LAZY);
        dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices", RTLD_LAZY);
        dlopen("/System/Library/PrivateFrameworks/AppleMediaServicesUI.framework/AppleMediaServicesUI", RTLD_LAZY);
        dlopen("/System/Library/PrivateFrameworks/StoreServices.framework/StoreServices", RTLD_LAZY);
    });
}

static NSString *SSRegionForStoreFront(NSString *front) {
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
    if (!front.length) {
        return @"未知地区";
    }
    NSString *code = [[front componentsSeparatedByString:@","].firstObject componentsSeparatedByString:@"-"].firstObject;
    return map[code] ?: (code.length ? [NSString stringWithFormat:@"地区 [%@]", code] : @"未知地区");
}

#pragma mark - Unified Account Model & Backend (AMS Primary + StoreServices Fallback)

@interface SSAccountItem : NSObject
@property (nonatomic, strong) id rawAccount;
@property (nonatomic, assign) BOOL isAMS;
@property (nonatomic, assign, getter=isActive) BOOL active;
@property (nonatomic, copy) NSString *firstName;
@property (nonatomic, copy) NSString *lastName;
@property (nonatomic, copy) NSString *accountName;
@property (nonatomic, copy) NSString *storeFrontIdentifier;
@end

@implementation SSAccountItem
@end

static SS_ACAccountStore *SSGetAMSAccountStore(void) {
    SSLoadPrivateFrameworks();
    Class storeCls = objc_getClass("ACAccountStore");
    if (storeCls && [storeCls respondsToSelector:@selector(ams_sharedAccountStore)]) {
        return [(id)storeCls ams_sharedAccountStore];
    }
    return nil;
}

static SSAccountStore *SSGetLegacyAccountStore(void) {
    SSLoadPrivateFrameworks();
    Class storeCls = objc_getClass("SSAccountStore");
    if (storeCls && [storeCls respondsToSelector:@selector(defaultStore)]) {
        return [(id)storeCls defaultStore];
    }
    return nil;
}

static NSMutableArray<SSAccountItem *> *SSFetchAccounts(void) {
    NSMutableArray<SSAccountItem *> *items = [NSMutableArray array];

    // 1. Primary: Native iOS 16+ AppleMediaServices (ACAccountStore)
    SS_ACAccountStore *amsStore = SSGetAMSAccountStore();
    if (amsStore && [amsStore respondsToSelector:@selector(ams_iTunesAccounts)]) {
        NSArray<SS_ACAccount *> *rawAccounts = [amsStore ams_iTunesAccounts];
        SS_ACAccount *activeAcc = [amsStore respondsToSelector:@selector(ams_activeiTunesAccount)]
            ? [amsStore ams_activeiTunesAccount]
            : nil;
        NSString *activeID = [activeAcc respondsToSelector:@selector(identifier)] ? [activeAcc identifier] : nil;

        for (SS_ACAccount *acc in rawAccounts) {
            if ([acc respondsToSelector:@selector(ams_isLocalAccount)] && [acc ams_isLocalAccount]) {
                continue;
            }
            NSString *username = [acc respondsToSelector:@selector(username)] ? [acc username] : nil;
            if (!username.length) {
                continue;
            }
            SSAccountItem *item = [[SSAccountItem alloc] init];
            item.rawAccount = acc;
            item.isAMS = YES;
            item.accountName = username;
            item.firstName = [acc respondsToSelector:@selector(ams_firstName)] ? [acc ams_firstName] : nil;
            item.lastName = [acc respondsToSelector:@selector(ams_lastName)] ? [acc ams_lastName] : nil;
            item.storeFrontIdentifier = [acc respondsToSelector:@selector(ams_storefront)] ? [acc ams_storefront] : nil;

            NSString *accID = [acc respondsToSelector:@selector(identifier)] ? [acc identifier] : nil;
            BOOL isActive = NO;
            if (activeID.length && accID.length) {
                isActive = [accID isEqualToString:activeID];
            } else if ([acc respondsToSelector:@selector(isActive)]) {
                isActive = [acc isActive];
            }
            item.active = isActive;
            [items addObject:item];
        }
    }

    if (items.count > 0) {
        return items;
    }

    // 2. Fallback: Legacy StoreServices (SSAccountStore)
    SSAccountStore *ssStore = SSGetLegacyAccountStore();
    if (ssStore && [ssStore respondsToSelector:@selector(accounts)]) {
        for (SSAccount *acc in [ssStore accounts]) {
            if ([acc respondsToSelector:@selector(isLocalAccount)] && [acc isLocalAccount]) {
                continue;
            }
            NSString *name = [acc respondsToSelector:@selector(accountName)] ? [acc accountName] : nil;
            if (!name.length) {
                continue;
            }
            SSAccountItem *item = [[SSAccountItem alloc] init];
            item.rawAccount = acc;
            item.isAMS = NO;
            item.accountName = name;
            item.firstName = [acc respondsToSelector:@selector(firstName)] ? [acc firstName] : nil;
            item.lastName = [acc respondsToSelector:@selector(lastName)] ? [acc lastName] : nil;
            item.storeFrontIdentifier = [acc respondsToSelector:@selector(storeFrontIdentifier)] ? [acc storeFrontIdentifier] : nil;
            item.active = [acc respondsToSelector:@selector(isActive)] ? [acc isActive] : NO;
            [items addObject:item];
        }
    }

    return items;
}

static void SSNotifyStoreFrontChanged(void) {
    SSLoadPrivateFrameworks();
    Class deviceCls = objc_getClass("SSDevice");
    if (deviceCls && [deviceCls respondsToSelector:@selector(currentDevice)]) {
        SSDevice *device = [(id)deviceCls currentDevice];
        if ([device respondsToSelector:@selector(reloadStoreFrontIdentifier)]) {
            [device reloadStoreFrontIdentifier];
        }
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:@"ACAccountStoreDidChangeNotification" object:nil];
}

static void SSActivateAccount(SSAccountItem *item, void (^completion)(BOOL success, NSError *error)) {
    if (item.isAMS) {
        SS_ACAccountStore *amsStore = SSGetAMSAccountStore();
        SS_ACAccount *acc = (SS_ACAccount *)item.rawAccount;
        if (!amsStore || !acc) {
            NSError *err = [NSError errorWithDomain:@"StoreSwitcher" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无法访问 AppleMediaServices 账号存储"}];
            completion(NO, err);
            return;
        }
        if ([acc respondsToSelector:@selector(setActive:)]) {
            [acc setActive:YES];
        }
        if ([amsStore respondsToSelector:@selector(ams_saveAccount:verifyCredentials:)]) {
            SS_AMSBinaryPromise *promise = [amsStore ams_saveAccount:acc verifyCredentials:NO];
            if (promise && [promise respondsToSelector:@selector(addFinishBlock:)]) {
                [promise addFinishBlock:^(BOOL success, NSError *error) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        completion(success && !error, error);
                    });
                }];
                return;
            }
        }
        if ([amsStore respondsToSelector:@selector(saveAccount:withCompletionHandler:)]) {
            [amsStore saveAccount:acc withCompletionHandler:^(BOOL success, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(success && !error, error);
                });
            }];
            return;
        }
        NSError *err = [NSError errorWithDomain:@"StoreSwitcher" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"当前系统不支持保存 AMS 账号"}];
        completion(NO, err);
        return;
    }

    // Legacy StoreServices fallback
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SSAccountStore *ssStore = SSGetLegacyAccountStore();
        SSAccount *acc = (SSAccount *)item.rawAccount;
        NSError *err = nil;
        BOOL ok = NO;
        if (ssStore && acc) {
            [acc setActive:YES];
            ok = [ssStore saveAccount:acc verifyCredentials:NO error:&err];
        } else {
            err = [NSError errorWithDomain:@"StoreSwitcher" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"无法访问 StoreServices 账号存储"}];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(ok && !err, err);
        });
    });
}

static void SSRemoveAccount(SSAccountItem *item, void (^completion)(BOOL success, NSError *error)) {
    if (item.isAMS) {
        SS_ACAccountStore *amsStore = SSGetAMSAccountStore();
        SS_ACAccount *acc = (SS_ACAccount *)item.rawAccount;
        if (amsStore && acc && [amsStore respondsToSelector:@selector(removeAccount:withCompletionHandler:)]) {
            [amsStore removeAccount:acc withCompletionHandler:^(BOOL success, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(success && !error, error);
                });
            }];
            return;
        }
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SSAccountStore *ssStore = SSGetLegacyAccountStore();
        SSAccount *acc = (SSAccount *)item.rawAccount;
        NSError *err = nil;
        if (ssStore && acc && !item.isAMS) {
            [ssStore removeAccount:acc error:&err];
        } else {
            err = [NSError errorWithDomain:@"StoreSwitcher" code:-4 userInfo:@{NSLocalizedDescriptionKey: @"删除账号失败"}];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(err == nil, err);
        });
    });
}

#pragma mark - Switcher UI

@interface SSAccountsViewController : UITableViewController
@property (nonatomic, strong) NSMutableArray<SSAccountItem *> *accounts;
@property (nonatomic, assign) BOOL isSwitching;
@property (nonatomic, strong) id activeAuthTask;
@end

@implementation SSAccountsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"切换账号";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self
        action:@selector(ss_close)];
    UIBarButtonItem *addBtn = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
        target:self
        action:@selector(ss_addAccount)];
    addBtn.accessibilityLabel = @"添加新账号";
    self.navigationItem.rightBarButtonItems = @[self.editButtonItem, addBtn];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"SSCell"];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self ss_reloadAccounts];
}

- (void)ss_reloadAccounts {
    self.accounts = SSFetchAccounts();
    self.editButtonItem.enabled = (self.accounts.count > 0);
    [self ss_updateEmptyState];
    [self.tableView reloadData];
}

- (void)ss_updateEmptyState {
    if (self.accounts.count == 0) {
        UILabel *label = [[UILabel alloc] init];
        label.text = @"未找到已保存的 App Store 账号\n点击右上角 + 添加新账号";
        label.textColor = [UIColor secondaryLabelColor];
        label.textAlignment = NSTextAlignmentCenter;
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        label.numberOfLines = 0;
        self.tableView.backgroundView = label;
    } else {
        self.tableView.backgroundView = nil;
    }
}

- (void)ss_addAccount {
    if (self.isSwitching || self.activeAuthTask) {
        return;
    }
    SSLoadPrivateFrameworks();
    Class optionsCls = objc_getClass("AMSAuthenticateOptions");
    Class taskCls = objc_getClass("AMSUIAuthenticateTask");
    if (!optionsCls || !taskCls) {
        NSError *err = [NSError errorWithDomain:@"StoreSwitcher" code:-10 userInfo:@{NSLocalizedDescriptionKey: @"无法加载系统 AppleMediaServicesUI 登录组件"}];
        [self ss_showError:err title:@"添加账号失败"];
        return;
    }

    SS_AMSAuthenticateOptions *options = [[optionsCls alloc] init];
    if ([options respondsToSelector:@selector(setAuthenticationType:)]) {
        options.authenticationType = 2; // AMSAuthenticationTypeAlways (interactive sign-in)
    }
    if ([options respondsToSelector:@selector(setCanMakeAccountActive:)]) {
        options.canMakeAccountActive = NO; // Add account without switching active account
    }
    if ([options respondsToSelector:@selector(setAllowServerDialogs:)]) {
        options.allowServerDialogs = YES;
    }
    if ([options respondsToSelector:@selector(setEphemeral:)]) {
        options.ephemeral = NO; // Persist into ACAccountStore
    }

    SS_AMSUIAuthenticateTask *task = [(SS_AMSUIAuthenticateTask *)[taskCls alloc]
        initWithAccount:nil
        presentingViewController:self
        options:options];
    if (!task || ![task respondsToSelector:@selector(performAuthentication)]) {
        NSError *err = [NSError errorWithDomain:@"StoreSwitcher" code:-11 userInfo:@{NSLocalizedDescriptionKey: @"当前系统版本不支持原生添加账号任务"}];
        [self ss_showError:err title:@"添加账号失败"];
        return;
    }

    self.activeAuthTask = task;
    SS_AMSPromise *promise = [task performAuthentication];
    if (!promise || ![promise respondsToSelector:@selector(addFinishBlock:)]) {
        self.activeAuthTask = nil;
        NSError *err = [NSError errorWithDomain:@"StoreSwitcher" code:-12 userInfo:@{NSLocalizedDescriptionKey: @"无法启动系统登录流程"}];
        [self ss_showError:err title:@"添加账号失败"];
        return;
    }

    __weak typeof(self) weakSelf = self;
    [promise addFinishBlock:^(id result, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            strongSelf.activeAuthTask = nil;

            if (error) {
                BOOL isCancelled = ([error.domain isEqualToString:@"AMSErrorDomain"] && error.code == 6)
                    || ([error.domain isEqualToString:@"AKAuthenticationErrorDomain"] && error.code == -7003)
                    || error.code == NSUserCancelledError;
                if (!isCancelled) {
                    [strongSelf ss_showError:error title:@"添加账号失败"];
                }
                return;
            }

            [strongSelf ss_reloadAccounts];
        });
    }];
}

- (void)ss_showError:(NSError *)error title:(NSString *)title {
    NSString *msg = error.localizedDescription.length ? error.localizedDescription : @"发生未知错误";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)ss_close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.accounts.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"SSCell" forIndexPath:indexPath];
    SSAccountItem *acc = self.accounts[indexPath.row];
    UIListContentConfiguration *cfg = [UIListContentConfiguration subtitleCellConfiguration];
    NSString *region = SSRegionForStoreFront(acc.storeFrontIdentifier);
    if (acc.firstName.length) {
        NSString *fullName = acc.lastName.length
            ? [NSString stringWithFormat:@"%@ %@", acc.firstName, acc.lastName]
            : acc.firstName;
        cfg.text = fullName;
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
    if (self.isSwitching) {
        return;
    }

    SSAccountItem *acc = self.accounts[indexPath.row];
    if (acc.isActive) {
        [self ss_close];
        return;
    }

    self.isSwitching = YES;
    self.view.userInteractionEnabled = NO;

    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [spinner startAnimating];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    cell.accessoryView = spinner;

    __weak typeof(self) weakSelf = self;
    SSActivateAccount(acc, ^(BOOL success, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        strongSelf.isSwitching = NO;
        strongSelf.view.userInteractionEnabled = YES;
        cell.accessoryView = nil;

        if (!success) {
            [strongSelf ss_reloadAccounts];
            [strongSelf ss_showError:error title:@"切换账号失败"];
            return;
        }

        SSNotifyStoreFrontChanged();

        // Dismiss both the switcher sheet and the stale AppStore Account modal so the storefront refreshes cleanly.
        UIViewController *presenter = strongSelf.presentingViewController;
        [strongSelf dismissViewControllerAnimated:YES completion:^{
            if (presenter) {
                [presenter dismissViewControllerAnimated:YES completion:nil];
            }
        }];
    });
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return (tableView.editing && !self.accounts[indexPath.row].isActive)
        ? UITableViewCellEditingStyleDelete
        : UITableViewCellEditingStyleNone;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete || self.isSwitching) {
        return;
    }
    SSAccountItem *acc = self.accounts[indexPath.row];
    if (acc.isActive) {
        return;
    }

    __weak typeof(self) weakSelf = self;
    SSRemoveAccount(acc, ^(BOOL success, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        if (!success) {
            [strongSelf ss_showError:error title:@"删除账号失败"];
            return;
        }
        NSUInteger idx = [strongSelf.accounts indexOfObject:acc];
        if (idx != NSNotFound) {
            [strongSelf.accounts removeObjectAtIndex:idx];
            [strongSelf.tableView deleteRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:idx inSection:0]]
                                        withRowAnimation:UITableViewRowAnimationAutomatic];
            [strongSelf ss_updateEmptyState];
        } else {
            [strongSelf ss_reloadAccounts];
        }
    });
}

@end

#pragma mark - App Store Hook

@interface AppStoreAccountViewController : UIViewController
- (void)ss_installSwitcherButtonIfNeeded;
- (void)ss_openSwitcher;
@end

%hook AppStoreAccountViewController

- (void)viewDidLoad {
    %orig;
    [self ss_installSwitcherButtonIfNeeded];
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [self ss_installSwitcherButtonIfNeeded];
}

%new
- (void)ss_installSwitcherButtonIfNeeded {
    UIViewController *vc = (UIViewController *)self;
    for (UIBarButtonItem *item in vc.navigationItem.leftBarButtonItems) {
        if (item.tag == kSSSwitcherButtonTag) {
            return;
        }
    }

    UIBarButtonItem *btn = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"person.2.circle"]
        style:UIBarButtonItemStylePlain
        target:self
        action:@selector(ss_openSwitcher)];
    btn.tag = kSSSwitcherButtonTag;
    btn.accessibilityLabel = @"切换账号";

    NSArray<UIBarButtonItem *> *existing = vc.navigationItem.leftBarButtonItems;
    if (existing.count > 0) {
        vc.navigationItem.leftBarButtonItems = [existing arrayByAddingObject:btn];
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
    SSLoadPrivateFrameworks();
    Class accountVC = objc_getClass("AppStore.AccountViewController");
    if (accountVC) {
        %init(AppStoreAccountViewController = accountVC);
    }
}
