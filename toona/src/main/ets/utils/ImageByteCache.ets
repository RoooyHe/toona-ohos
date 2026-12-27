// Cache compressed bytes, leaving ownership of decoded images with the visible components.
export class ImageByteCache {
  private entries: Map<string, ArrayBuffer> = new Map<string, ArrayBuffer>();
  private requests: Map<string, Promise<ArrayBuffer>> = new Map<string, Promise<ArrayBuffer>>();
  private bytes: number = 0;
  private capacity: number;

  constructor(capacity: number = 12 * 1024 * 1024) {
    this.capacity = capacity;
  }

  async load(key: string, fetchBytes: () => Promise<ArrayBuffer>): Promise<ArrayBuffer> {
    const hit: ArrayBuffer | undefined = this.entries.get(key);
    if (hit) {
      this.entries.delete(key);
      this.entries.set(key, hit);
      return hit;
    }
    const pending: Promise<ArrayBuffer> | undefined = this.requests.get(key);
    if (pending) {
      return pending;
    }
    const request: Promise<ArrayBuffer> = fetchBytes();
    this.requests.set(key, request);
    try {
      const data: ArrayBuffer = await request;
      if (data.byteLength === 0) {
        throw new Error('Empty image');
      }
      if (data.byteLength <= this.capacity) {
        while (this.entries.size > 0 && (this.bytes + data.byteLength > this.capacity || this.entries.size >= 128)) {
          const oldest: string = this.entries.keys().next().value;
          this.remove(oldest);
        }
        this.entries.set(key, data);
        this.bytes += data.byteLength;
      }
      return data;
    } finally {
      this.requests.delete(key);
    }
  }

  remove(key: string): void {
    const entry: ArrayBuffer | undefined = this.entries.get(key);
    if (entry) {
      this.bytes -= entry.byteLength;
      this.entries.delete(key);
    }
  }
}
