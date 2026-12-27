import { notificationManager } from '@kit.NotificationKit';
import { pushService } from '@kit.PushKit';
import { RandomUtil, SPHelper } from '@wondertek/wdkitlib';
import { Session } from '../models/DataModels';
import { buildPusher, HttpPusher, normalizeGateway, PushConfig } from '../models/types/PusherTypes';
import { PusherHttpClient } from '../network/clients/PusherHttpClient';

export class DevicePush {
  private currentSession: () => Session | null;
  private client: PusherHttpClient;
  private queue: Promise<void> = Promise.resolve();

  constructor(client: PusherHttpClient, session: () => Session | null) {
    this.client = client;
    this.currentSession = session;
  }

  private key(session: Session): string {
    return 'device_push_' + JSON.stringify([session.homeServer, session.userId, session.deviceId]);
  }

  private check(session: Session): void {
    if (this.currentSession() !== session) {
      throw new Error('登录账号已变更');
    }
  }

  private async persist(session: Session, value: string): Promise<void> {
    SPHelper.default.saveSync(this.key(session), value);
    await SPHelper.default.flush();
  }

  async settings(): Promise<PushConfig> {
    const session: Session | null = this.currentSession();
    if (!session) {
      throw new Error('请先登录');
    }
    const raw: string = await SPHelper.default.get(this.key(session), '') as string;
    this.check(session);
    const empty: PushConfig = { gateway: '', binding: '' };
    if (!raw) {
      return empty;
    }
    const config: PushConfig = JSON.parse(raw) as PushConfig;
    return normalizeGateway(config.gateway) && /^[a-f0-9]{32}$/.test(config.binding) ? config : empty;
  }

  // Serialize startup reconciliation, token rotation and the user's settings changes.
  update(gateway?: string, token?: string): Promise<void> {
    const session: Session | null = this.currentSession();
    if (!session) {
      return Promise.reject(new Error('请先登录'));
    }
    const work: Promise<void> = this.queue.then(() => this.reconcile(session, gateway, token));
    this.queue = work.catch(() => {});
    return work;
  }

  private async reconcile(session: Session, gateway?: string, token?: string): Promise<void> {
    this.check(session);
    const config: PushConfig = await this.settings();
    this.check(session);
    if (gateway === undefined && !config.gateway) {
      return;
    }
    if (gateway === '') {
      if (config.binding) {
        const previous: HttpPusher[] = await this.client.list(config.binding);
        for (const pusher of previous) {
          this.check(session);
          await this.client.remove(pusher.pushkey);
        }
        await this.persist(session, '');
      }
      return;
    }
    const url: string = normalizeGateway(gateway === undefined ? config.gateway : gateway);
    if (!url || !session.homeServer.startsWith('https://')) {
      throw new Error('推送网关和 Matrix 服务器都需要 HTTPS');
    }
    let key: string = '';
    try {
      if (!await notificationManager.isNotificationEnabled()) {
        throw new Error('Notifications disabled');
      }
      key = token || await pushService.getToken();
    } catch (error) {
      throw new Error('请检查通知权限和华为推送服务');
    }
    this.check(session);
    if (!key) {
      throw new Error('无法获取设备推送令牌');
    }
    const next: PushConfig = {
      gateway: url, binding: config.binding || RandomUtil.generateUUIDRandom().replace(/-/g, '').toLowerCase()
    };
    if (!/^[a-f0-9]{32}$/.test(next.binding)) {
      throw new Error('生成设备注册标识失败');
    }
    const previous: HttpPusher[] = config.binding ? await this.client.list(config.binding) : [];
    this.check(session);
    await this.client.set(buildPusher(next, key));
    this.check(session);
    try {
      await this.persist(session, JSON.stringify(next));
    } catch (error) {
      this.check(session);
      if (!config.binding) {
        await this.client.remove(key);
      }
      throw new Error('无法保存推送设置');
    }
    for (const old of previous) {
      if (old.pushkey !== key) {
        this.check(session);
        await this.client.remove(old.pushkey);
      }
    }
  }

  async logout(): Promise<void> {
    const session: Session | null = this.currentSession();
    if (!session) {
      return;
    }
    await this.queue;
    try {
      const config: PushConfig = await this.settings();
      if (!config.binding) {
        return;
      }
      await this.update('');
      await pushService.deleteToken().catch(() => {});
    } catch (error) {
      // If the homeserver is offline, invalidate the device token before switching accounts.
      await pushService.deleteToken().catch(() => {});
      await this.persist(session, '').catch(() => {});
    }
  }
}
