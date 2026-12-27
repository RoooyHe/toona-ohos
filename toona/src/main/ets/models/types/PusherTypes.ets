export const pushAppId: string = 'com.roooyhe.toona';
export const notifyPath: string = '/_matrix/push/v1/notify';

export interface PushConfig {
  gateway: string;
  binding: string;
}

export interface PushTarget {
  roomId: string;
  binding: string;
}

export interface HttpPusher {
  app_id: string;
  pushkey: string;
  kind: string | null;
  profile_tag?: string;
  app_display_name?: string;
  device_display_name?: string;
  lang?: string;
  append?: boolean;
  data?: Record<string, string>;
}

export interface PusherList {
  pushers: HttpPusher[];
}

export function normalizeGateway(input: string): string {
  const address: string = input.trim().replace(/\/$/, '');
  const host: string = address.endsWith(notifyPath) ? address.substring(0, address.length - notifyPath.length) : address;
  if (host.length > 267 || !/^https:\/\/[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+(?::[1-9][0-9]{0,4})?$/i.test(host)) {
    return '';
  }
  const port: string = host.substring(8).split(':')[1];
  if (port && Number(port) > 65535) {
    return '';
  }
  return host.toLowerCase() + notifyPath;
}

export function buildPusher(config: PushConfig, token: string): HttpPusher {
  const data: Record<string, string> = {
    'url': config.gateway, 'format': 'event_id_only', 'binding': config.binding
  };
  const body: HttpPusher = {
    app_id: pushAppId, pushkey: token, kind: 'http', profile_tag: config.binding,
    app_display_name: 'Toona', device_display_name: 'HarmonyOS', lang: 'zh-CN', append: false, data: data
  };
  return body;
}

export function matchesTarget(target: PushTarget, config: PushConfig): boolean {
  return !!config.gateway && /^[a-f0-9]{32}$/.test(config.binding) && target.binding === config.binding &&
    /^![^\s\x00-\x1f]{1,254}$/.test(target.roomId);
}
