import { Message } from '../models/DataModels';

export function formatTime(timestamp: number): string {
  const date: Date = new Date(timestamp);
  return date.getHours().toString().padStart(2, '0') + ':' + date.getMinutes().toString().padStart(2, '0');
}

export function startsMessageGroup(messages: Message[], index: number): boolean {
  if (index <= 0 || index >= messages.length) {
    return true;
  }
  const current: Message = messages[index];
  const previous: Message = messages[index - 1];
  const gap: number = current.timestamp - previous.timestamp;
  return !current.sender || current.sender !== previous.sender || gap < 0 || gap >= 300000 ||
    previous.type === 'm.room.member' || previous.type === 'm.room.create' ||
    shouldShowTimeGroup(messages, index);
}

export function getTimeGroupLabel(timestamp: number): string {
  const date: Date = new Date(timestamp);
  const today: Date = new Date();
  const yesterday: Date = new Date(today);
  yesterday.setDate(yesterday.getDate() - 1);

  if (date.toDateString() === today.toDateString()) {
    return '今天';
  } else if (date.toDateString() === yesterday.toDateString()) {
    return '昨天';
  } else {
    return date.toLocaleDateString('zh-CN', { month: 'long', day: 'numeric' });
  }
}

export function shouldShowTimeGroup(messages: Message[], index: number): boolean {
  if (index === 0) {
    return true;
  }
  const currentTime: number = messages[index].timestamp;
  const prevTime: number = messages[index - 1].timestamp;
  const currentDate: string = new Date(currentTime).toDateString();
  const prevDate: string = new Date(prevTime).toDateString();
  return currentDate !== prevDate;
}

export function getReplySenderName(sender: string): string {
  const colonIndex: number = sender.indexOf(':');
  return colonIndex > 0 ? sender.substring(1, colonIndex) : sender;
}
