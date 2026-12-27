import { BaseHttpClient } from './BaseHttpClient';
import { HttpPusher, PusherList, pushAppId } from '../../models/types/PusherTypes';

export class PusherHttpClient {
  private client: BaseHttpClient;

  constructor(client: BaseHttpClient) {
    this.client = client;
  }

  async list(binding: string): Promise<HttpPusher[]> {
    const result: PusherList = await this.client.get<PusherList>('/pushers');
    return result.pushers.filter((item: HttpPusher) => item.app_id === pushAppId &&
      item.kind === 'http' && item.profile_tag === binding);
  }

  async set(body: HttpPusher): Promise<void> {
    await this.client.post<void>('/pushers/set', body);
  }

  async remove(token: string): Promise<void> {
    const body: HttpPusher = { app_id: pushAppId, pushkey: token, kind: null };
    await this.set(body);
  }
}
