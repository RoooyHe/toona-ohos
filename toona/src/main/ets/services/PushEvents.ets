import { PushTarget } from '../models/types/PusherTypes';

// A cold-start Want arrives before the navigation stack and account are ready.
export class PushEvents {
  private pending: PushTarget | null = null;
  private listener: ((target: PushTarget) => void) | null = null;
  onToken: ((token: string) => void) | null = null;

  receive(room: Object | undefined, binding: Object | undefined): void {
    if (typeof room !== 'string' || typeof binding !== 'string' || room.length > 255 || binding.length !== 32) {
      return;
    }
    const target: PushTarget = { roomId: room, binding: binding };
    if (this.listener) {
      this.listener(target);
    } else {
      this.pending = target;
    }
  }

  attach(listener: (target: PushTarget) => void): void {
    this.listener = listener;
    if (this.pending) {
      const target: PushTarget = this.pending;
      this.pending = null;
      listener(target);
    }
  }

  detach(): void {
    this.listener = null;
    this.onToken = null;
    this.pending = null;
  }
}

export const pushEvents: PushEvents = new PushEvents();
