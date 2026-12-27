import { describe, expect, it } from '@ohos/hypium';
import { buildPusher, HttpPusher, matchesTarget, normalizeGateway, PushConfig, PushTarget } from '../main/ets/models/types/PusherTypes';
import { PushEvents } from '../main/ets/services/PushEvents';

export default function pushTest(): void {
  describe('devicePush', () => {
    const binding: string = '0123456789abcdef0123456789abcdef';
    const url: string = 'https://push.example.org/_matrix/push/v1/notify';
    const config: PushConfig = { gateway: url, binding: binding };

    it('normalizes a gateway origin and keeps a valid notify URL', 0, () => {
      expect(normalizeGateway(' https://push.example.org/ ')).assertEqual(url);
      expect(normalizeGateway(url)).assertEqual(url);
      expect(normalizeGateway('https://push.example.org:8443')).assertEqual(
        'https://push.example.org:8443/_matrix/push/v1/notify');
    });

    it('rejects insecure, ambiguous and credential-bearing gateway addresses', 0, () => {
      expect(normalizeGateway('http://push.example.org')).assertEqual('');
      expect(normalizeGateway('https://user:pass@push.example.org')).assertEqual('');
      expect(normalizeGateway(url + '?secret=123')).assertEqual('');
      expect(normalizeGateway('https://push.example.org:65536')).assertEqual('');
      expect(normalizeGateway('https://push.example.org/other')).assertEqual('');
    });

    it('requests only event identifiers and binds the registration to this device', 0, () => {
      const body: HttpPusher = buildPusher(config, 'sample');
      expect(body.app_id).assertEqual('com.roooyhe.toona');
      expect(body.pushkey).assertEqual('sample');
      expect(body.kind).assertEqual('http');
      expect(body.append === false).assertTrue();
      expect(body.data?.['format']).assertEqual('event_id_only');
      expect(body.data?.['url']).assertEqual(url);
      expect(body.data?.['binding']).assertEqual(binding);
      expect(body.profile_tag).assertEqual(binding);
    });

    it('queues a cold notification once and dispatches a warm one immediately', 0, () => {
      const events: PushEvents = new PushEvents();
      const opened: string[] = [];
      const listener = (item: PushTarget): void => {
        if (matchesTarget(item, config)) {
          opened.push(item.roomId);
        }
      };
      events.receive('!cold:example.org', binding);
      events.attach(listener);
      events.attach(listener);
      events.receive('!warm:example.org', binding);
      events.receive('!other:example.org', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
      events.receive('not a room', binding);
      events.receive(42, binding);
      expect(opened.length).assertEqual(2);
      expect(opened[0]).assertEqual('!cold:example.org');
      expect(opened[1]).assertEqual('!warm:example.org');
      events.detach();
      events.receive('!later:example.org', binding);
      expect(opened.length).assertEqual(2);
    });
  });
}
