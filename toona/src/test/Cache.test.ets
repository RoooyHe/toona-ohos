import { describe, expect, it } from '@ohos/hypium';
import { ImageByteCache } from '../main/ets/utils/ImageByteCache';
import { messageScope } from '../main/ets/utils/MessageScope';

export default function cacheTest(): void {
  describe('roomCache', () => {
    it('different account, device and server cannot share a message key', 0, () => {
      const base: string = messageScope('https://example.org', '@a:test', 'phone');
      expect(base).assertEqual(messageScope('https://example.org/', '@a:test', 'phone'));
      expect(base !== messageScope('https://example.org', '@b:test', 'phone')).assertTrue();
      expect(base !== messageScope('https://example.org', '@a:test', 'tablet')).assertTrue();
      expect(base !== messageScope('https://other.org', '@a:test', 'phone')).assertTrue();
    });

    it('concurrent image loads share one request and retain the hot item', 0, async () => {
      const cache: ImageByteCache = new ImageByteCache(4);
      let downloads: number = 0;
      const read = async (): Promise<ArrayBuffer> => {
        downloads++;
        return new ArrayBuffer(2);
      };
      const first: Promise<ArrayBuffer> = cache.load('a', read);
      const second: Promise<ArrayBuffer> = cache.load('a', read);
      expect((await first) === (await second)).assertTrue();
      expect(downloads).assertEqual(1);
      await cache.load('b', read);
      await cache.load('a', read);
      await cache.load('c', read);
      await cache.load('a', read);
      expect(downloads).assertEqual(3);
      await cache.load('b', read);
      expect(downloads).assertEqual(4);
    });

    it('failed and oversized images are not retained', 0, async () => {
      const cache: ImageByteCache = new ImageByteCache(2);
      let failed: boolean = false;
      try {
        await cache.load('a', async (): Promise<ArrayBuffer> => {
          throw new Error('offline');
        });
      } catch (error) {
        failed = true;
      }
      expect(failed).assertTrue();
      const large: ArrayBuffer = await cache.load('a', () => Promise.resolve(new ArrayBuffer(3)));
      expect(large.byteLength).assertEqual(3);
      const fresh: ArrayBuffer = await cache.load('a', () => Promise.resolve(new ArrayBuffer(1)));
      expect(fresh.byteLength).assertEqual(1);
    });
  });
}
