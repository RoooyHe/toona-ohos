import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { Configuration } from '@kit.AbilityKit';
import { pushService } from '@kit.PushKit';
import { pushEvents } from '../services/PushEvents';

const DOMAIN = 0x0000;

export default class ToonaAbility extends UIAbility {
  private onToken: (token: string) => void = (token: string) => {
    pushEvents.onToken?.(token);
  };

  private receivePush(want: Want): void {
    pushEvents.receive(want.parameters?.['toonaRoom'], want.parameters?.['toonaBinding']);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.receivePush(want);
  }
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate<number>('systemColorMode', this.context.config.colorMode ?? -1);
    this.receivePush(want);
    try {
      if (canIUse('SystemCapability.Push.PushService')) {
        pushService.on('tokenUpdate', this, this.onToken);
      }
    } catch (error) {
      hilog.warn(DOMAIN, 'Toona', 'Push token updates unavailable');
    }
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onConfigurationUpdate(config: Configuration): void {
    if (config.colorMode !== undefined) {
      AppStorage.setOrCreate<number>('systemColorMode', config.colorMode);
    }
  }

  onDestroy(): void {
    pushEvents.detach();
    try {
      if (canIUse('SystemCapability.Push.PushService')) {
        pushService.off('tokenUpdate', this.onToken);
      }
    } catch (error) {
      hilog.warn(DOMAIN, 'Toona', 'Push listener unavailable');
    }
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'testTag', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/AppNavigation', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load AppNavigation. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading AppNavigation.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}
