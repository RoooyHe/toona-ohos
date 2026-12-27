// Matrix event IDs alone cannot identify which account received an event.
export function messageScope(server: string, userId: string, deviceId: string): string {
  if (!server || !userId) {
    throw new Error('Missing account for message storage');
  }
  return JSON.stringify([server.replace(/\/$/, ''), userId, deviceId]) + ':';
}
