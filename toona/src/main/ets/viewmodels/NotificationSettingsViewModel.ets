import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { PushRule, PushRules } from '../models/types/PushTypes';
import { normalizeGateway, PushConfig } from '../models/types/PusherTypes';
import { IPushManager } from '../services/PushManager';
import { ToastUtils } from '../utils/ToastUtils';

export class NotificationSettingsViewModel {
  private push: IPushManager;
  private busy: boolean = false;
  private gateway: string = '';
  private status: string = '';
  private muted: string[] = [];
  private rulesFailed: boolean = false;
  onChange: (gateway: string, status: string, busy: boolean, rooms: string[], failed: boolean) => void =
    () => {};

  constructor(push: IPushManager) {
    this.push = push;
  }

  private notify(): void {
    this.onChange(this.gateway, this.status, this.busy, this.muted, this.rulesFailed);
  }

  async refresh(): Promise<void> {
    if (this.busy) {
      return;
    }
    try {
      const config: PushConfig = await this.push.device.settings();
      this.gateway = config.gateway;
      const allowed: boolean = await notificationManager.isNotificationEnabled();
      this.status = !this.gateway ? '此设备尚未注册推送' :
        (allowed ? '此设备已配置推送' : '已配置推送，系统通知权限已关闭');
    } catch (error) {
      this.status = '读取通知设置失败';
    }
    this.notify();
  }

  async loadMuted(): Promise<void> {
    try {
      const rules: PushRules = await this.push.getPushRules();
      const rooms: PushRule[] = rules.global?.room || [];
      this.muted = rooms.filter((room: PushRule) => room.enabled &&
        (room.actions.length === 0 || room.actions.includes('dont_notify'))).map((room: PushRule) => room.rule_id);
      this.rulesFailed = false;
    } catch (error) {
      this.rulesFailed = true;
    }
    this.notify();
  }

  async unmute(id: string): Promise<void> {
    try {
      await this.push.deletePushRule('global', 'room', id);
      this.muted = this.muted.filter((room: string) => room !== id);
      this.notify();
    } catch (error) {
      ToastUtils.show('取消静音失败');
    }
  }

  async save(input: string, context: common.UIAbilityContext, disable: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    const gateway: string = disable ? '' : normalizeGateway(input);
    if (!disable && !gateway) {
      ToastUtils.show('请输入 HTTPS 网关地址，例如 https://push.example.org');
      return;
    }
    this.busy = true;
    this.status = disable ? '正在取消注册…' : '正在注册此设备…';
    this.notify();
    try {
      if (!disable && !await notificationManager.isNotificationEnabled()) {
        await notificationManager.requestEnableNotification(context);
      }
      if (!disable && !await notificationManager.isNotificationEnabled()) {
        this.status = '请在系统设置中允许通知';
        return;
      }
      await this.push.device.update(gateway);
      this.gateway = gateway;
      this.status = disable ? '已关闭此设备推送' : '已向 Matrix 服务器注册此设备';
    } catch (error) {
      this.status = disable ? '取消注册失败，请联网后重试' : '注册失败，请检查通知权限、推送服务和服务器配置';
    } finally {
      this.busy = false;
      this.notify();
    }
  }
}
