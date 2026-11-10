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

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(0x0000, 'testTag', 'EntryAbility onWindowStageCreate');
    try {
      const props = windowStage.getMainWindowSync().getWindowProperties()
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