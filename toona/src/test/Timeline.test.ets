import { describe, expect, it } from '@ohos/hypium';
import { Message } from '../main/ets/models/DataModels';
import { mergeMessages, refreshTimeline, visibleMessages } from '../main/ets/utils/Timeline';
import { ListDataSource } from '../main/ets/utils/ListDataSource';

class ChangeRecorder implements DataChangeListener {
  added: number = -1;
  reloads: number = 0;
  onDataReloaded(): void {
    this.reloads++;
  }
  onDataAdd(index: number): void {
    this.added = index;
  }
  onDataMove(from: number, to: number): void {}
  onDataChange(index: number): void {}
  onDataDelete(index: number): void {}
  onDataAdded(index: number): void {}
  onDataMoved(from: number, to: number): void {}
  onDataChanged(index: number): void {}
  onDataDeleted(index: number): void {}
  onDatasetChange(operations: DataOperation[]): void {}
}

function message(id: string): Message {
  const content: Record<string, string | object> = { 'body': id };
  const item: Message = Message.createPendingMessage('!room:test', content);
  item.eventId = id;
  return item;
}

export default function timelineTest(): void {
  describe('timeline', () => {
    it('a redaction hides both the current event and a late preview', 0, () => {
      const removed: Set<string> = new Set<string>();
      const redaction: Message = message('redaction');
      redaction.type = 'm.room.redaction';
      redaction.redacts = 'target';
      expect(visibleMessages([message('target'), redaction], removed).length).assertEqual(0);
      const preview: Message[] = visibleMessages([message('target'), message('other')], removed);
      expect(preview.length).assertEqual(1);
      expect(preview[0].eventId).assertEqual('other');
    });
    it('fresh history replaces cached rows and keeps concurrent messages', 0, () => {
      const old: Message = message('old');
      const stale: Message = message('a');
      const fresh: Message = message('a');
      const live: Message = message('b');
      const pending: Message = message('temp_1');
      const items: Message[] = refreshTimeline([old, stale, live, pending], [old, stale], [fresh, message('b')]);
      expect(items.length).assertEqual(3);
      expect(items[0] === fresh).assertTrue();
      expect(items[1].eventId).assertEqual('b');
      expect(items[2] === pending).assertTrue();
    });

    it('empty server history clears the provisional rows', 0, () => {
      const cached: Message[] = [message('a')];
      expect(refreshTimeline(cached, cached, []).length).assertEqual(0);
    });
    it('history overlap keeps chronological order and live item', 0, () => {
      const live: Message = message('b');
      const result: Message[] = mergeMessages([live], [message('a'), message('a'), message('b')], true);
      expect(result.length).assertEqual(2);
      expect(result[0].eventId).assertEqual('a');
      expect(result[1] === live).assertTrue();
    });

    it('replaying sync does not append duplicates or invalidate the list', 0, () => {
      const current: Message[] = [message('a')];
      const next: Message[] = mergeMessages(current, [message('b'), message('b')], false);
      expect(next.length).assertEqual(2);
      expect(next[1].eventId).assertEqual('b');
      expect(current.length).assertEqual(1);
      expect(mergeMessages(next, [message('b')], false) === next).assertTrue();
    });

    it('lazy source tracks prepend and removal', 0, () => {
      const source: ListDataSource<string> = new ListDataSource<string>();
      source.replace(['b']);
      source.replace(['a', 'b']);
      expect(source.totalCount()).assertEqual(2);
      expect(source.getData(0)).assertEqual('a');
      source.replace([]);
      expect(source.totalCount()).assertEqual(0);
    });

    it('new message only invalidates its row and detached listeners stay silent', 0, () => {
      const source: ListDataSource<string> = new ListDataSource<string>();
      const listener: ChangeRecorder = new ChangeRecorder();
      source.replace(['a']);
      source.registerDataChangeListener(listener);
      source.replace(['a', 'b']);
      expect(listener.added).assertEqual(1);
      expect(listener.reloads).assertEqual(0);
      source.replace(['x', 'a', 'b']);
      expect(listener.reloads).assertEqual(1);
      source.unregisterDataChangeListener(listener);
      source.replace([]);
      expect(listener.reloads).assertEqual(1);
    });
  });
}
