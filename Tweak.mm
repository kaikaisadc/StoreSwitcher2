#import <UIKit/UIKit.h>
#import "SSViewController.h"

@interface AppStoreAccountViewController: UIViewController
@end

%hook AppStoreAccountViewController

- (id)init {
  return %orig;
}

- (void)viewDidLoad {
  %orig;
  UIImage *icon = nil;
  if (@available(iOS 13.0, *)) {
    icon = [UIImage systemImageNamed:@"person.2.circle"];
  }
  UIBarButtonItem *switcherButton = icon
    ? [[UIBarButtonItem alloc] initWithImage:icon style:UIBarButtonItemStylePlain target:self action:@selector(openSwitcher:)]
    : [[UIBarButtonItem alloc] initWithTitle:@"切换" style:UIBarButtonItemStylePlain target:self action:@selector(openSwitcher:)];

  UIBarButtonItem *existing = [self navigationItem].leftBarButtonItem;
  if (existing) {
    [self navigationItem].leftBarButtonItems = @[existing, switcherButton];
  } else {
    [self navigationItem].leftBarButtonItem = switcherButton;
  }
}

%new
- (void)openSwitcher:(UIButton *)button {
  SSViewController *viewController = [[SSViewController alloc] init];
  [viewController setModalPresentationStyle:UIModalPresentationPageSheet];
  [self presentViewController:viewController animated:YES completion:nil];
}

%end

%ctor {
  Class accountVC = objc_getClass("AppStore.AccountViewController");
  if (accountVC) {
    %init(AppStoreAccountViewController = accountVC);
  }
}
