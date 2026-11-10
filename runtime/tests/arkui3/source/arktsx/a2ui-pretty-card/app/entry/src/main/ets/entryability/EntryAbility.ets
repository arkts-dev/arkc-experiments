import UIAbility from '@ohos.app.ability.UIAbility';
import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import Want from '@ohos.app.ability.Want';
import window from '@ohos.window';
import { BusinessError } from '@ohos.base';
import hilog from '@ohos.hilog';

interface WindowPropertiesWithId extends window.WindowProperties {
  id: number
}

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, 'prettycardshow', 'EntryAbility onCreate');
    // ArktsXComponent reads the ability context and window id from AppStorage.
    AppStorage.setOrCreate('UIABILITY_CONTEXT', this.context);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(0x0000, 'prettycardshow', 'EntryAbility onWindowStageCreate');
    try {
      const props = windowStage.getMainWindowSync().getWindowProperties();
      AppStorage.setOrCreate('WINDOW_ID', (props as WindowPropertiesWithId).id);
    } catch (error) {
      hilog.info(0x0000, 'prettycardshow', 'getWindowProperties failed');
    }
    windowStage.loadContent('pages/Index', (err: BusinessError<void> | null): void => {
      if (err && err.code) {
        hilog.error(0x0000, 'prettycardshow', 'loadContent error');
        return;
      }
      hilog.info(0x0000, 'prettycardshow', 'loadContent ok');
    });
  }
}
