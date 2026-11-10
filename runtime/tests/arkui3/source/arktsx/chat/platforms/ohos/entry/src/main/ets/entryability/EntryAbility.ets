import UIAbility from '@ohos.app.ability.UIAbility';
import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import Want from '@ohos.app.ability.Want';
import window from '@ohos.window';
import { BusinessError } from '@ohos.base'
import hilog from '@ohos.hilog'
import abilityAccessCtrl, { Permissions } from '@ohos.abilityAccessCtrl'

interface WindowPropertiesWithId extends window.WindowProperties {
  id: number
}

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, 'testTag', 'EntryAbility onCreate');
    AppStorage.setOrCreate('UIABILITY_CONTEXT', this.context)
  }

  /** The app's main window, kept so the foreground/background pair can reach it. */
  private mainWindow: window.Window | undefined = undefined

  onForeground(): void {
    // Back in front: hold the screen again. onWindowStageCreate covers the first
    // entry; this covers a return from the background.
    try {
      this.mainWindow?.setWindowKeepScreenOn(true)
    } catch (error) {
      // Either the window is gone by the time the callback runs, or this OS
      // build does not implement the API. Both leave nothing to hold.
      hilog.warn(0x0000, 'testTag', `onForeground setWindowKeepScreenOn: ${error}`)
    }
  }

  onBackground(): void {
    // Out of sight: let the system timeout apply again.
    try {
      this.mainWindow?.setWindowKeepScreenOn(false)
    } catch (error) {
      hilog.warn(0x0000, 'testTag', `onBackground setWindowKeepScreenOn: ${error}`)
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(0x0000, 'testTag', 'EntryAbility onWindowStageCreate');
    try {
      const win = windowStage.getMainWindowSync()
      this.mainWindow = win
      // Hold the screen while the chat is in the foreground. This is the
      // platform's own API (`OH_WindowManager_SetWindowKeepScreenOn` under the
      // hood) and it takes the window object directly — no window id to guess,
      // unlike the DeviceInfo.keepScreenOn bridge, which needs one and is only
      // correct once the ability has told the app what it is.
      win.setWindowKeepScreenOn(true)
      const props = win.getWindowProperties()
      // id is available at runtime since API 9, but SDK 20 type defs omit it
      AppStorage.setOrCreate('WINDOW_ID', (props as WindowPropertiesWithId).id)
    } catch (_) {}

    try {
      let atManager = abilityAccessCtrl.createAtManager();
      let permissions: Array<Permissions> = ['ohos.permission.CAMERA', 'ohos.permission.MICROPHONE', 'ohos.permission.READ_PASTEBOARD'];
      atManager.requestPermissionsFromUser(this.context, permissions).then((result) => {
        hilog.info(0x0000, 'testTag', 'Camera permission request result: ' + result.authResults[0]);
      }).catch(() => {
        hilog.info(0x0000, 'testTag', 'Camera permission request failed');
      });
    } catch (e) {
      hilog.info(0x0000, 'testTag', 'Permission request error');
    }

    windowStage.loadContent('pages/Index', (err: BusinessError<void> | null): void => {
      hilog.info(0x0000, 'testTag', 'loadContent entering');
      if (err && err.code) {
        hilog.info(0x0000, 'testTag', 'loadContent error');
        return;
      }
    });
  }
}
