/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#import "Arkui3ViewController.h"
#include <string>
#include "graphics/ios/engine.h"

// Platform context passed to StartApplication and forwarded to ArkTS.
struct ForeignContext {
    void* environment;   // JavaVM* on Android, nullptr on iOS
    void* appContext;    // jobject Activity on Android, nullptr on iOS
};

extern "C" {
    int LoadVirtualMachine(const char* bootFiles, const char* anFiles, const char* userFilesDir, const char* appLibPath, void** vmInstanceOut);
    int StartApplication(const char* className, const char* funcName, int width, int height, ForeignContext* foreignContext);
    int EnterApplication(const char* className, const char* funcName);
    int StopApplication(const char* className, const char* funcName);
}

typedef NS_ENUM(uint32_t, HIDKeyCode) {
    HIDKeyCodeDelete = 42,
    HIDKeyCodeTab = 43,
    HIDKeyCodeEnter = 158
};

@implementation Arkui3ViewController {
    std::string _appEntry;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _appEntry = "";
    }
    return self;
}

- (void)setAppEntryPoint:(const char*)entryPoint {
    _appEntry = entryPoint ? entryPoint : "";
}

- (std::string)getAbcDirectoryPath {
    NSBundle *mainBundle = [NSBundle mainBundle];
    NSString *resourcePath = [mainBundle resourcePath];
    NSString *abcPath = [resourcePath stringByAppendingPathComponent:@"abc"];
    return std::string([abcPath UTF8String]);
}

- (std::string)getNativeLibraryPath {
    NSBundle *mainBundle = [NSBundle mainBundle];
    NSString *frameworksPath = [mainBundle privateFrameworksPath];
    return std::string([frameworksPath UTF8String]);
}

- (std::string)getBootPathsString {
    NSString *abcPath = [NSString stringWithUTF8String:[self getAbcDirectoryPath].c_str()];

    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSArray *abcFiles = [fileManager contentsOfDirectoryAtPath:abcPath error:nil];
    NSMutableArray<NSString *> *abcPaths = [NSMutableArray array];

    // etsstdlib.abc MUST be first in the boot list
    NSString *etsstdlibPath = [abcPath stringByAppendingPathComponent:@"etsstdlib.abc"];
    if ([fileManager fileExistsAtPath:etsstdlibPath]) {
        [abcPaths addObject:etsstdlibPath];
    }

    for (NSString *file in abcFiles) {
        if ([file hasSuffix:@".abc"] && ![file isEqualToString:@"etsstdlib.abc"]) {
            [abcPaths addObject:[abcPath stringByAppendingPathComponent:file]];
        }
    }

    return std::string([[abcPaths componentsJoinedByString:@":"] UTF8String]);
}

-(void)startApplication {
    if (_appEntry.empty()) {
        fprintf(stderr, "[ARKUI3] ERROR: appEntryPoint not set!\n");
        return;
    }

    fprintf(stderr, "[ARKUI3] Welcome to ios_main, arkts entry: %s\n", _appEntry.c_str());

    std::string bootPaths = [self getBootPathsString];
    std::string anFiles = "";  // No AOT files
    std::string nativeLibPath = [self getNativeLibraryPath];

    int const loaded = LoadVirtualMachine(bootPaths.c_str(), anFiles.c_str(), anFiles.c_str(), nativeLibPath.c_str(), nullptr);

    // Process any pending engine events before starting the app
    getEngine().checkEvents();

    CGFloat scale = [UIScreen mainScreen].scale;
    CGSize size = self.view.frame.size;
    int res = StartApplication(_appEntry.c_str(), "start", size.width * scale, size.height * scale, nullptr);

    CADisplayLink *displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(displayLinkFired:)];
    [displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)displayLinkFired:(CADisplayLink *)displayLink {
    if (!_appEntry.empty()) {
        EnterApplication(_appEntry.c_str(), "enter");
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

-(void)loadView {
    [super loadView];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.device = MTLCreateSystemDefaultDevice();
    if (!self.device) {
        NSLog(@"Metal dont support");
        return;
    }

    self.commandQueue = [self.device newCommandQueue];
    self.defaultLibrary = [self.device newDefaultLibrary];

    self.metalLayer = [CAMetalLayer layer];
    self.metalLayer.device = self.device;
    self.metalLayer.opaque = NO;
    self.metalLayer.backgroundColor = [UIColor clearColor].CGColor;
    self.metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    self.metalLayer.contentsGravity = kCAGravityResize;
    self.metalLayer.framebufferOnly = YES;
    self.metalLayer.frame = self.view.layer.bounds;
    [self.metalLayer removeAllAnimations];
    [self.metalLayer setNeedsDisplayOnBoundsChange: YES];

    [self.view.layer addSublayer: self.metalLayer];
    self.view.multipleTouchEnabled = YES;
    self.activeTouches = [NSMutableSet set];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];

    CGFloat scale = [UIScreen mainScreen].scale;
    CGSize size = self.view.bounds.size;

    self.metalLayer.frame = self.view.layer.bounds;
    self.metalLayer.contentsScale = scale;
    self.metalLayer.drawableSize = CGSizeMake(size.width * scale, size.height * scale);

    NSLog(@"viewDidAppear: view size: w=%f, h=%f, scale=%f", size.width, size.height, scale);

    getEngine().setWindow(self.view.window);
    getEngine().setViewController(self);
    getEngine().setContentScale(scale);
    getEngine().setMetalData(self.metalLayer.device, self.metalLayer, self.commandQueue);
    [self startApplication];

    // Register for keyboard notifications
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
}


- (void)showKeyboard {
    if (!self.keyboardVisible) {
        self.keyboardVisible = YES;
        [self becomeFirstResponder];
    }
}

- (void)hideKeyboard {
    if (self.keyboardVisible) {
        [self resignFirstResponder];
        self.keyboardVisible = NO;
    }
}

- (void)keyboardWillShow:(NSNotification *)notification {
    NSDictionary *info = notification.userInfo;
    CGRect keyboardFrame = [info[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat duration = [info[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    NSInteger curveValue = [info[UIKeyboardAnimationCurveUserInfoKey] integerValue];
    UIViewAnimationCurve curve = (UIViewAnimationCurve)curveValue;

    // Calculate overlap between keyboard and view in screen coordinates
    CGRect viewFrameInScreen = [self.view convertRect:self.view.bounds toView:nil];
    CGRect intersection = CGRectIntersection(keyboardFrame, viewFrameInScreen);
    CGFloat overlap = intersection.size.height;

    if (overlap > 0) {
        self.keyboardOffset = overlap;

        // Resize metal layer to visible area (above keyboard)
        CGFloat scale = [UIScreen mainScreen].scale;
        CGFloat visibleHeight = self.view.bounds.size.height - overlap;
        self.metalLayer.frame = CGRectMake(0, 0, self.view.bounds.size.width, visibleHeight);
        self.metalLayer.drawableSize = CGSizeMake(self.view.bounds.size.width * scale,
                                                   visibleHeight * scale);

        // Notify engine about the reduced visible area for layout adjustment
        Engine::ResizeEvent resizeEvent = {
            static_cast<int>(self.view.bounds.size.width),
            static_cast<int>(visibleHeight)
        };
        getEngine().pushEvent(std::move(resizeEvent));
    }
}

- (void)keyboardWillHide:(NSNotification *)notification {
    self.keyboardOffset = 0;

    // Restore metal layer to full size
    CGFloat scale = [UIScreen mainScreen].scale;
    self.metalLayer.frame = self.view.layer.bounds;
    self.metalLayer.drawableSize = CGSizeMake(self.view.bounds.size.width * scale,
                                               self.view.bounds.size.height * scale);

    // Restore full visible area
    Engine::ResizeEvent resizeEvent = {
        static_cast<int>(self.view.bounds.size.width),
        static_cast<int>(self.view.bounds.size.height)
    };
    getEngine().pushEvent(std::move(resizeEvent));
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (void)lockOrientation:(NSNumber *)locked {
    self.orientationLocked = [locked boolValue];
    [self setNeedsUpdateOfSupportedInterfaceOrientations];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    if (self.orientationLocked) {
        return UIInterfaceOrientationMaskPortrait;
    }
    // Matches the app Info.plist (portrait + landscape, no upside-down).
    return UIInterfaceOrientationMaskAllButUpsideDown;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.activeTouches addObjectsFromArray:[touches allObjects]];
    [self handleTouches:self.activeTouches kind:1];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self handleTouches:self.activeTouches kind:3];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    // Send up event with the ended touches before removing them
    [self handleTouches:touches kind:2];
    for (UITouch *touch in touches) {
        [self.activeTouches removeObject:touch];
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self handleTouches:touches kind:2];
    [self.activeTouches removeAllObjects];
}

- (BOOL)canBecomeFirstResponder {
    return self.keyboardVisible;
}

- (BOOL)hasText {
    return YES;
}

- (void)insertText:(NSString *)text {
    // Ignore empty text
    if (text.length == 0) return;

    Engine& engine = getEngine();
    NSString *firstChar = [text substringToIndex:1];

    // Handle special keys that should be sent as KEY events instead of text
    if ([firstChar isEqualToString:@"\n"] || [firstChar isEqualToString:@"\r"]) {
        Engine::KeyEvent keyEvent;
        keyEvent.key = HIDKeyCodeEnter;
        keyEvent.scancode = 0;
        keyEvent.mods = 0;
        keyEvent.isDown = true;
        engine.pushEvent(std::move(keyEvent));

        // Also push key up
        Engine::KeyEvent keyUp;
        keyUp.key = HIDKeyCodeEnter;
        keyUp.scancode = 0;
        keyUp.mods = 0;
        keyUp.isDown = false;
        engine.pushEvent(std::move(keyUp));
        return;
    }

    if ([firstChar isEqualToString:@"\t"]) {
        Engine::KeyEvent keyEvent;
        keyEvent.key = HIDKeyCodeTab;
        keyEvent.scancode = 0;
        keyEvent.mods = 0;
        keyEvent.isDown = true;
        engine.pushEvent(std::move(keyEvent));

        Engine::KeyEvent keyUp;
        keyUp.key = HIDKeyCodeTab;
        keyUp.scancode = 0;
        keyUp.mods = 0;
        keyUp.isDown = false;
        engine.pushEvent(std::move(keyUp));
        return;
    }

    // Regular text input
    Engine::TextEvent textEvent;
    textEvent.text = std::string([text UTF8String]);
    textEvent.startSelection = -1;
    textEvent.endSelection = -1;
    textEvent.isCommit = true;
    engine.pushEvent(std::move(textEvent));
}

- (void)deleteBackward {
    Engine::KeyEvent keyEvent;
    keyEvent.key = HIDKeyCodeDelete;
    keyEvent.scancode = 0;
    keyEvent.mods = 0;
    keyEvent.isDown = true;
    getEngine().pushEvent(std::move(keyEvent));

    Engine::KeyEvent keyUp;
    keyUp.key = HIDKeyCodeDelete;
    keyUp.scancode = 0;
    keyUp.mods = 0;
    keyUp.isDown = false;
    getEngine().pushEvent(std::move(keyUp));
}

- (void)pressesCancelled:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    [self pressesEnded:presses withEvent:event];
}

- (void)handleTouches:(NSSet<UITouch *> *)touches kind:(int)kind {
    Engine& engine = getEngine();
    NSInteger countFinger = touches.count;
    if (countFinger == 0) return;

    // Sort touches by timestamp for consistent finger ordering
    NSArray<UITouch *> *sortedTouches = [[touches allObjects] sortedArrayUsingDescriptors:@[
        [NSSortDescriptor sortDescriptorWithKey:@"timestamp" ascending:YES]
    ]];

    if (kind == 1 || kind == 2) {
        Engine::TapEvent tapEvent;
        tapEvent.count = (int)countFinger;
        tapEvent.target = 0;
        tapEvent.button = 0;
        tapEvent.isDown = (kind == 1);

        int i = 0;
        for (UITouch *touch in sortedTouches) {
            CGPoint location = [touch locationInView:self.view];
            tapEvent.x[i] = (int)round(location.x);
            tapEvent.y[i] = (int)round(location.y);
            i++;
        }

        engine.pushEvent(std::move(tapEvent));
    } else if (kind == 3) {
        Engine::MoveEvent moveEvent;
        moveEvent.count = (int)countFinger;
        moveEvent.target = 0;

        int i = 0;
        for (UITouch *touch in sortedTouches) {
            CGPoint location = [touch locationInView:self.view];
            moveEvent.x[i] = (int)round(location.x);
            moveEvent.y[i] = (int)round(location.y);
            i++;
        }

        engine.pushEvent(std::move(moveEvent));
    }
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    const float scale = [UIScreen mainScreen].scale;
    CGRect frame = CGRectMake(0, 0, size.width, size.height);
    self.metalLayer.frame = frame;
    self.metalLayer.drawableSize = CGSizeMake(size.width * scale, size.height * scale);

    getEngine().pushEvent(Engine::ResizeEvent{static_cast<int>(size.width), static_cast<int>(size.height)});
}

@end
