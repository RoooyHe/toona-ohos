// Keep the data source attached while ArkUI creates only the visible ListItems.
export class ListDataSource<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (!this.listeners.includes(listener)) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index: number = this.listeners.indexOf(listener);
    if (index >= 0) {
      this.listeners.splice(index, 1);
    }
  }

  replace(items: T[]): void {
    const previous: T[] = this.items;
    if (items === previous) {
      return;
    }
    this.items = items;
    const appended: boolean = items.length === previous.length + 1 &&
      previous.every((item: T, index: number) => item === items[index]);
    for (const listener of this.listeners) {
      if (appended) {
        listener.onDataAdd(previous.length);
      } else {
        listener.onDataReloaded();
      }
    }
  }
}
