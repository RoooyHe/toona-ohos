import { ListDataSource } from '../utils/ListDataSource';
import { Room } from '../models/DataModels';
import { getThemeColors } from '../utils/ThemeManager';
import { AppLogger } from '../utils/AppLogger';
import { ISyncManager } from '../services/SyncManager';
import { IRoomManager } from '../services/RoomManager';

enum FilterType {
  ALL = 'all',
  UNREAD = 'unread',
  DM = 'dm',
  ROOM = 'room',
  FAVORITE = 'favorite',
  INVITE = 'invite',
  SPACE = "space"
}

@Builder
export function RoomListPageBuilder(name: string, param: Object) {
  RoomListPage({ filterType: param as FilterType })
}

@Component
struct RoomListPage {
  @Prop @Watch('refreshVisibleRooms') filterType: FilterType = FilterType.ALL;
  private rooms: Room[] = [];
  @State isLoading: boolean = true;
  @State @Watch('refreshVisibleRooms') searchQuery: string = '';
  private favoriteRoomIds: Set<string> = new Set<string>();
  private logger = AppLogger.getLogger(RoomListPage);
  onNavigateToRoom: (room: Room) => void = () => {};
  syncManager: ISyncManager | null = null;
  roomManager: IRoomManager | null = null;
  private roomSource: ListDataSource<Room> = new ListDataSource<Room>();
  private pendingRooms: Map<string, Room | null> = new Map<string, Room | null>();
  private subscriptions: Array<() => void> = [];
  @State visibleCount: number = 0;

  aboutToAppear(): void {
    const sync: ISyncManager | null = this.syncManager;
    if (sync) {
      const queueRoom = (room: Room): void => {
        this.pendingRooms.set(room.id, room);
      };
      this.subscriptions.push(sync.setRoomUpdatedCallback(queueRoom));
      this.subscriptions.push(sync.setRoomInvitedCallback(queueRoom));
      this.subscriptions.push(sync.setRoomLeftCallback((id: string) => {
        this.pendingRooms.set(id, null);
      }));
      this.subscriptions.push(sync.setSyncSuccessCallback(() => {
        if (!this.isLoading && this.pendingRooms.size > 0) {
          this.applyRoomChanges();
        }
      }));
    }
    this.loadRooms();
  }

  aboutToDisappear(): void {
    for (const unsubscribe of this.subscriptions) {
      unsubscribe();
    }
    this.subscriptions = [];
  }

  private async loadRooms(): Promise<void> {
    try {
      this.rooms = this.roomManager ? await this.roomManager.getRooms() : [];
    } catch (error) {
      this.logger.error('Failed to load rooms:', error);
    } finally {
      this.applyRoomChanges();
      this.isLoading = false;
    }
  }

  private applyRoomChanges(): void {
    const byId: Map<string, Room> = new Map<string, Room>();
    for (const room of this.rooms) {
      byId.set(room.id, room);
    }
    this.pendingRooms.forEach((room: Room | null, id: string) => {
      if (room) {
        if (!room.lastEvent) {
          room.lastEvent = byId.get(id)?.lastEvent;
        }
        byId.set(id, room);
      } else {
        byId.delete(id);
      }
    });
    this.pendingRooms.clear();
    this.rooms = Array.from(byId.values());
    this.rooms.sort((a: Room, b: Room) => (b.lastEventTime || 0) - (a.lastEventTime || 0));
    this.favoriteRoomIds.clear();
    for (const room of this.rooms) {
      if (room.tags && room.tags['m.favourite']) {
        this.favoriteRoomIds.add(room.id);
      }
    }
    this.refreshVisibleRooms();
  }

  private refreshVisibleRooms(): void {
    const visible: Room[] = this.getFilteredRooms();
    this.roomSource.replace(visible);
    this.visibleCount = visible.length;
  }

  private roomKey(room: Room): string {
    return JSON.stringify([room.id, room.getDisplayName(), room.avatarUrl || '', String(room.unreadCount),
      String(room.lastEventTime), room.lastEvent?.event_id || '', String(this.favoriteRoomIds.has(room.id)),
      String(room.isSpace)]);
  }

  @Builder
  buildRoomListContent() {
    List() {
      LazyForEach(this.roomSource, (room: Room) => {
        ListItem() {
          Column() {
            Row() {
              Stack() {
                Column() {
                  if (room.avatarUrl) {
                    Image(room.avatarUrl)
                      .width(50)
                      .height(50)
                      .borderRadius(25);
                  } else {
                    Text(room.getDisplayName().charAt(0).toUpperCase())
                      .fontSize(20)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(getThemeColors().onPrimary)
                      .width(50)
                      .height(50)
                      .borderRadius(25)
                      .backgroundColor(getThemeColors().primary)
                      .textAlign(TextAlign.Center);
                  }

                  if (this.favoriteRoomIds.has(room.id)) {
                    Text('★')
                      .fontSize(14)
                      .fontColor(getThemeColors().warning)
                      .position({ x: 35, y: -3 });
                  }
                }
                .alignItems(HorizontalAlign.Start);
              }
              .width(50)
              .margin({ right: 12 });

              Column() {
                Row() {
                  Text(room.getDisplayName())
                    .fontSize(16)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(getThemeColors().text)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1);

                  Text(this.formatTimestamp(room.lastEventTime))
                    .fontSize(12)
                    .fontColor(getThemeColors().textSecondary);
                }
                .width('100%');

                if (room.unreadCount && room.unreadCount > 0) {
                  Row() {
                    Text(this.getMessageBodyFromContent(room.lastEvent?.content) || '')
                      .fontSize(14)
                      .fontColor(getThemeColors().textSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1);

                    Text(room.unreadCount > 99 ? '99+' : room.unreadCount.toString())
                      .fontSize(12)
                      .fontColor(getThemeColors().onPrimary)
                      .backgroundColor(room.unreadCount > 0 ? getThemeColors().primary : getThemeColors().textFaint)
                      .borderRadius(10)
                      .padding({
                        left: room.unreadCount > 99 ? 4 : 8,
                        right: room.unreadCount > 99 ? 4 : 8,
                        top: 2,
                        bottom: 2
                      });
                  }
                  .width('100%')
                  .margin({ top: 4 });
                } else {
                  Text(this.getMessageBodyFromContent(room.lastEvent?.content) || '')
                    .fontSize(14)
                    .fontColor(getThemeColors().textSecondary)
                    .opacity(0.7)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 4 });
                }
              }
              .layoutWeight(1);
            }
            .width('100%')
            .padding({
              top: 12,
              bottom: 12,
              left: 20,
              right: 20
            })
            .backgroundColor(getThemeColors().bg)
            .onClick(() => {
              this.navigateToRoom(room);
            });

            Divider()
              .color(getThemeColors().divider)
              .padding({ left: 82 });
          }
          .width('100%');
        };
      }, (room: Room) => this.roomKey(room));
    }
    .width('100%')
    .backgroundColor(getThemeColors().bg)
    .onReachStart(() => {
    })
    .onReachEnd(() => {
    });
  }

  getFilteredRooms(): Room[] {
    let filtered = this.rooms;
    const favoriteIds = this.favoriteRoomIds;

    if (this.filterType === FilterType.UNREAD) {
      filtered = filtered.filter(room => (room.unreadCount && room.unreadCount > 0) && room.isSpace !== true);
    } else if (this.filterType === FilterType.DM) {
      filtered = filtered.filter(room => room.isDirect === true);
    } else if (this.filterType === FilterType.ROOM) {
      filtered = filtered.filter(room => room.isDirect !== true && room.isSpace !== true);
    } else if (this.filterType === FilterType.FAVORITE) {
      filtered = filtered.filter(room => favoriteIds.has(room.id) && room.isSpace !== true);
    } else if (this.filterType === FilterType.SPACE) {
      filtered = filtered.filter(room => room.isSpace === true);
    } else {
      filtered = filtered.filter(room => room.isSpace !== true);
    }

    if (this.searchQuery.trim()) {
      const query = this.searchQuery.toLowerCase();
      filtered = filtered.filter(room => {
        const name = room.getDisplayName().toLowerCase();
        const topic = (room.topic || '').toLowerCase();
        return name.includes(query) || topic.includes(query);
      });
    }

    return filtered;
  }

  navigateToRoom(room: Room) {
    this.onNavigateToRoom(room);
  }

  formatTimestamp(timestamp: number | undefined): string {
    if (!timestamp) {
      return '';
    }
    const date = new Date(timestamp);
    const now = new Date();
    const diff = now.getTime() - date.getTime();

    if (diff < 60000) {
      return '刚刚';
    } else if (diff < 3600000) {
      return Math.floor(diff / 60000) + '分钟前';
    } else if (diff < 86400000) {
      return Math.floor(diff / 3600000) + '小时前';
    } else if (date.getDate() === now.getDate() &&
      date.getMonth() === now.getMonth() &&
      date.getFullYear() === now.getFullYear()) {
      return date.toLocaleTimeString('zh-CN', { hour: '2-digit', minute: '2-digit' });
    } else {
      return date.toLocaleDateString('zh-CN', { month: 'short', day: 'numeric' });
    }
  }

  private getMessageBodyFromContent(content: Record<string, string | object> | undefined): string {
    if (content) {
      const body = content['body'];
      if (body !== undefined) {
        return String(body);
      }
    }
    return '';
  }


  build() {
    Stack() {
      Column() {
        if (this.isLoading) {
          Column() {
            LoadingProgress()
              .width(40)
              .height(40)
              .color(getThemeColors().primary);
            Text('加载中...')
              .fontSize(14)
              .fontColor(getThemeColors().textSecondary)
              .margin({ top: 10 });
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center);
        } else if (this.visibleCount === 0) {
          Column() {
            Text(this.searchQuery ? '没有找到房间' : '暂无房间')
              .fontSize(16)
              .fontColor(getThemeColors().textSecondary);
            Text(this.searchQuery ? '尝试其他关键词' : '点击上方 + 创建新房间')
              .fontSize(14)
              .fontColor(getThemeColors().textSecondary)
              .opacity(0.6)
              .margin({ top: 5 });
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center);
        } else {
          Column() {
            this.buildRoomListContent();
          }
          .width('100%')
          .layoutWeight(1);
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(getThemeColors().bg);
    }
    .width('100%')
    .height('100%');
  }
}

export { RoomListPage };
