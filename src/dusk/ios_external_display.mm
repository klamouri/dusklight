#include "dusk/ios_external_display.hpp"
#include "dusk/logging.h"

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#if defined(__IPHONE_27_0)
#define DUSK_HAS_SCENE_ACCESSORY 1
#else
#define DUSK_HAS_SCENE_ACCESSORY 0
#endif

namespace {
void* kGameFrameContext = &kGameFrameContext;

int PixelHeight(UIScreen* screen) {
    const CGSize size = screen.bounds.size;
    return static_cast<int>(MIN(size.width, size.height) * screen.nativeScale);
}
}  // namespace

@interface DuskDeviceRootViewController : UIViewController
@property(nonatomic, readonly) UIViewController* game;
@property(nonatomic) UILabel* notice;
@property(nonatomic) UIWindow* externalWindow;
@property(nonatomic) id accessoryRegistration;
@property(nonatomic) UIView* observedGameView;
@property(nonatomic) BOOL restoringGameFrame;
- (instancetype)initWithGame:(UIViewController*)game;
@end

@implementation DuskDeviceRootViewController

- (instancetype)initWithGame:(UIViewController*)game {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _game = game;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    self.notice = [[UILabel alloc] init];
    self.notice.text = @"Playing on the external display";
    self.notice.textColor = UIColor.lightGrayColor;
    self.notice.hidden = YES;
    self.notice.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.notice];
    [NSLayoutConstraint activateConstraints:@[
        [self.notice.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.notice.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
    ]];
    [self attachGame];
}

- (void)attachGame {
    [self addChildViewController:self.game];
    self.game.view.frame = self.view.bounds;
    self.game.view.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view insertSubview:self.game.view atIndex:0];
    [self.game didMoveToParentViewController:self];
    self.notice.hidden = YES;
    [self updatePresentation];
}

- (void)detachGame {
    [self.game willMoveToParentViewController:nil];
    [self.game.view removeFromSuperview];
    [self.game removeFromParentViewController];
    self.notice.hidden = NO;
    [self updatePresentation];
}

- (void)updatePresentation {
    [self setNeedsStatusBarAppearanceUpdate];
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    [self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
}

- (UIViewController*)attachedGame {
    return self.game.parentViewController == self ? self.game : nil;
}

- (UIViewController*)childViewControllerForStatusBarHidden {
    return [self attachedGame];
}

- (UIViewController*)childViewControllerForStatusBarStyle {
    return [self attachedGame];
}

- (UIViewController*)childViewControllerForHomeIndicatorAutoHidden {
    return [self attachedGame];
}

- (UIViewController*)childViewControllerForScreenEdgesDeferringSystemGestures {
    return [self attachedGame];
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return self.game.supportedInterfaceOrientations;
}

#if DUSK_HAS_SCENE_ACCESSORY
- (void)registerExternalDisplayAccessory:(Class)delegateClass API_AVAILABLE(ios(27.0)) {
    UISceneConfiguration* config = [UISceneConfiguration
        configurationWithName:@"external-display"
                  sessionRole:UIWindowSceneSessionRoleExternalDisplayNonInteractive];
    config.sceneClass = [UIWindowScene class];
    config.delegateClass = delegateClass;
    UISceneAccessoryRegistration* registration = [self
        registerSceneAccessory:[UISceneAccessory
                                   externalNonInteractiveSceneAccessoryWithConfiguration:config]];
    registration.enabled = YES;
    self.accessoryRegistration = registration;
}
#endif

- (void)showGameOnScene:(UIWindowScene*)scene {
    if (self.externalWindow != nil || [self attachedGame] == nil) {
        return;
    }
    [self detachGame];
    self.externalWindow = [[UIWindow alloc] initWithWindowScene:scene];
    self.externalWindow.backgroundColor = UIColor.blackColor;
    self.externalWindow.rootViewController = self.game;
    self.externalWindow.hidden = NO;
    [self.externalWindow layoutIfNeeded];
    [self observeGameFrame];
    dusk::ios::SetExternalDisplayRenderHeight(PixelHeight(scene.screen));
    DuskLog.info("External display connected, showing the game on it");
}

- (void)returnGameFromScene:(UIScene*)scene {
    if (self.externalWindow == nil || self.externalWindow.windowScene != scene) {
        return;
    }
    [self stopObservingGameFrame];
    self.externalWindow.rootViewController = nil;
    self.externalWindow.hidden = YES;
    self.externalWindow = nil;
    [self attachGame];
    [self.view.window layoutIfNeeded];
    dusk::ios::SetExternalDisplayRenderHeight(0);
    DuskLog.info("External display disconnected, game back on the device");
}

- (void)observeGameFrame {
    self.observedGameView = self.game.view;
    [self.observedGameView addObserver:self
                            forKeyPath:@"frame"
                               options:0
                               context:kGameFrameContext];
}

- (void)stopObservingGameFrame {
    [self.observedGameView removeObserver:self forKeyPath:@"frame" context:kGameFrameContext];
    self.observedGameView = nil;
}

- (void)observeValueForKeyPath:(NSString*)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id>*)change
                       context:(void*)context {
    if (context != kGameFrameContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    UIView* view = self.observedGameView;
    UIWindow* window = self.externalWindow;
    if (self.restoringGameFrame || window == nil || view.window != window ||
        CGRectEqualToRect(view.frame, window.bounds))
    {
        return;
    }
    self.restoringGameFrame = YES;
    view.frame = window.bounds;
    self.restoringGameFrame = NO;
    DuskLog.info("Kept the game sized to the external display");
}

@end

namespace {
__weak DuskDeviceRootViewController* g_deviceRoot = nil;
__weak UIWindowScene* g_pendingScene = nil;
}  // namespace

@interface DuskExternalDisplaySceneDelegate : UIResponder <UIWindowSceneDelegate>
@end

@implementation DuskExternalDisplaySceneDelegate

- (void)scene:(UIScene*)scene
    willConnectToSession:(UISceneSession*)session
                 options:(UISceneConnectionOptions*)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
        return;
    }
    if (g_deviceRoot == nil) {
        g_pendingScene = (UIWindowScene*)scene;
        return;
    }
    [g_deviceRoot showGameOnScene:(UIWindowScene*)scene];
}

- (void)sceneDidDisconnect:(UIScene*)scene {
    if (g_pendingScene == scene) {
        g_pendingScene = nil;
    }
    [g_deviceRoot returnGameFromScene:scene];
}

@end

namespace {
void InstallDeviceRoot(UIWindow* window, int attempts) {
    UIViewController* root = window.rootViewController;
    Class sdlController = NSClassFromString(@"SDL_uikitviewcontroller");
    Class sdlMetalView = NSClassFromString(@"SDL_uikitmetalview");
    if (g_deviceRoot != nil || sdlController == nil || ![root isKindOfClass:sdlController]) {
        return;
    }
    if (sdlMetalView == nil || ![root.view isKindOfClass:sdlMetalView]) {
        if (attempts > 0) {
            dispatch_after(
                dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{
                    InstallDeviceRoot(window, attempts - 1);
                });
        }
        return;
    }

    DuskDeviceRootViewController* deviceRoot =
        [[DuskDeviceRootViewController alloc] initWithGame:root];
    window.rootViewController = deviceRoot;
    g_deviceRoot = deviceRoot;
#if DUSK_HAS_SCENE_ACCESSORY
    if (@available(iOS 27.0, *)) {
        [deviceRoot registerExternalDisplayAccessory:[DuskExternalDisplaySceneDelegate class]];
    }
#endif
    if (g_pendingScene != nil) {
        [deviceRoot showGameOnScene:g_pendingScene];
        g_pendingScene = nil;
    }
}
}  // namespace

@interface DuskSceneConfigurationPatch : NSObject
@end

@implementation DuskSceneConfigurationPatch

+ (void)load {
    Class cls = NSClassFromString(@"SDLUIKitSceneDelegate");
    SEL sel = @selector(application:configurationForConnectingSceneSession:options:);
    Method method = cls != nil ? class_getInstanceMethod(cls, sel) : nullptr;
    if (method == nullptr) {
        DuskLog.warn("SDLUIKitSceneDelegate not found, external display fix disabled");
        return;
    }

    using ConfigFn = UISceneConfiguration* (*)(id, SEL, UIApplication*, UISceneSession*,
        UISceneConnectionOptions*);
    auto original = reinterpret_cast<ConfigFn>(method_getImplementation(method));
    auto replacement = ^UISceneConfiguration*(id delegate, UIApplication* app,
        UISceneSession* session, UISceneConnectionOptions* options) {
        if ([session.role isEqualToString:UIWindowSceneSessionRoleApplication]) {
            return original(delegate, sel, app, session, options);
        }
        UISceneConfiguration* config = [UISceneConfiguration configurationWithName:nil
                                                                       sessionRole:session.role];
        config.delegateClass = [DuskExternalDisplaySceneDelegate class];
        return config;
    };
    method_setImplementation(method, imp_implementationWithBlock(replacement));

    [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeKeyNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification* note) {
                                                    InstallDeviceRoot(note.object, 40);
                                                }];
}

@end
