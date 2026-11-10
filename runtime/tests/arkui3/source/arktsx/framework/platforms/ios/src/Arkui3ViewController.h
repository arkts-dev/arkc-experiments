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

#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>

@interface Arkui3ViewController : UIViewController <UIKeyInput>
    @property (nonatomic, strong) id<MTLDevice> device;
    @property (nonatomic, strong) id<MTLCommandQueue> commandQueue;
    @property (nonatomic, strong) CAMetalLayer *metalLayer;
    @property (nonatomic, strong) id<MTLLibrary> defaultLibrary;
    @property (nonatomic, strong) id<CAMetalDrawable> currentDrawable;
    @property (nonatomic) BOOL keyboardVisible;
    @property (nonatomic) CGFloat keyboardOffset;
    @property (nonatomic) BOOL orientationLocked;
    @property (nonatomic, strong) NSMutableSet<UITouch *> *activeTouches;

/// Sets the ArkTS application entry point class name (e.g. "arktsx.ui.demo.main.DemoLauncher").
/// Must be called before viewDidAppear (typically from AppDelegate's createRootViewController).
- (void)setAppEntryPoint:(const char*)entryPoint;

/// Show/hide the software keyboard.
- (void)showKeyboard;
- (void)hideKeyboard;

/// Lock the interface to portrait (used by the camera preview). Called from the
/// graphics engine on the main thread in response to requestOrientationLock.
- (void)lockOrientation:(NSNumber *)locked;
@end
