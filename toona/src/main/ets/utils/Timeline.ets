import { Message } from '../models/DataModels';

export function visibleMessages(items: Message[], removed: Set<string>): Message[] {
  for (const item of items) {
    if (item.redacts) {
      removed.add(item.redacts);
    }
  }
  return items.filter((item: Message) => item.type !== 'm.room.redaction' && !removed.has(item.eventId));
}

// Discard provisional rows only. Live syncs and local sends may arrive during the request.
export function refreshTimeline(current: Message[], preview: Message[], latest: Message[]): Message[] {
  const provisional: Set<Message> = new Set<Message>(preview);
  const live: Message[] = current.filter((item: Message) => !provisional.has(item));
  const result: Message[] = mergeMessages([], latest, false);
  return mergeMessages(result, live, false);
}

// A Matrix history page can overlap the live timeline or a retried sync.
export function mergeMessages(current: Message[], incoming: Message[], prepend: boolean): Message[] {
  const seen: Set<string> = new Set<string>(current.map((message: Message) => message.eventId));
  const added: Message[] = [];
  for (const message of incoming) {
    if (message.eventId && !seen.has(message.eventId)) {
      seen.add(message.eventId);
      added.push(message);
    }
  }
  if (added.length === 0) {
    return current;
  }
  return prepend ? added.concat(current) : current.concat(added);
}
