import { BaseHttpClient } from '../network/clients/BaseHttpClient';
import { RoomStateParser } from '../utils/RoomStateParser';
import { SyncRequest, SyncResponse, Event, RoomState } from '../models/MatrixTypes';
import { IAuthManager } from './AuthManager';
import { LocalDatabase } from '../database/LocalDatabase';
import { Room, Message, Session, TagInfo } from '../models/DataModels';
import { EventProcessor } from './EventProcessor';
import { CryptoService } from './CryptoService';
import { Context } from '@kit.AbilityKit';
import { AppLogger } from '../utils/AppLogger';

const DEFAULT_TIMEOUT = 30000;
const INITIAL_SYNC_TIMEOUT = 10000;

export interface ISyncManager {
  init(context: Context): Promise<void>;
  start(): Promise<void>;
  stop(): Promise<void>;
  setSyncSuccessCallback(callback: () => void): () => void;
  setSyncErrorCallback(callback: (error: Error) => void): void;
  setRoomUpdatedCallback(callback: (room: Room) => void): () => void;
  setRoomInvitedCallback(callback: (room: Room) => void): () => void;
  setRoomLeftCallback(callback: (roomId: string) => void): () => void;
  setNewMessagesCallback(callback: (roomId: string, messages: Message[]) => void): () => void;
  clearAllCallbacks(): void;
}

export class SyncManager implements ISyncManager {
  private logger = AppLogger.getLogger(SyncManager);
  private httpClient: BaseHttpClient;
  private authManager: IAuthManager;
  private localDatabase: LocalDatabase;
  private eventProcessor: EventProcessor;
  private cryptoService: CryptoService;
  private isRunning: boolean = false;
  private isInitialSync: boolean = true;
  private syncTimeout: number = DEFAULT_TIMEOUT;
  private syncTask: Promise<void> | null = null;
  private syncSuccessCallbacks: Array<() => void> = [];
  private syncErrorCallbacks: Array<(error: Error) => void> = [];
  private roomUpdatedCallbacks: Array<(room: Room) => void> = [];
  private roomInvitedCallbacks: Array<(room: Room) => void> = [];
  private roomLeftCallbacks: Array<(roomId: string) => void> = [];
  private newMessagesCallbacks: Array<(roomId: string, messages: Message[]) => void> = [];

  constructor(
    authManager: IAuthManager,
    localDatabase: LocalDatabase,
    eventProcessor: EventProcessor,
    cryptoService: CryptoService,
    httpClient: BaseHttpClient
  ) {
    this.authManager = authManager;
    this.localDatabase = localDatabase;
    this.eventProcessor = eventProcessor;
    this.cryptoService = cryptoService;
    this.httpClient = httpClient;
  }

  async init(context: Context): Promise<void> {
    await this.localDatabase.init(context);

    try {
      await this.cryptoService.initialize();
      this.logger.info('CryptoService initialized successfully');
    } catch (error) {
      this.logger.error('Failed to initialize CryptoService:', error);
    }
  }

  setSyncSuccessCallback(callback: () => void): () => void {
    if (!this.syncSuccessCallbacks.includes(callback)) {
      this.syncSuccessCallbacks.push(callback);
    }
    return () => {
      this.syncSuccessCallbacks = this.syncSuccessCallbacks.filter(item => item !== callback);
    };
  }

  setSyncErrorCallback(callback: (error: Error) => void): void {
    if (!this.syncErrorCallbacks.includes(callback)) {
      this.syncErrorCallbacks.push(callback);
    }
  }

  setRoomUpdatedCallback(callback: (room: Room) => void): () => void {
    if (!this.roomUpdatedCallbacks.includes(callback)) {
      this.roomUpdatedCallbacks.push(callback);
    }
    return () => {
      this.roomUpdatedCallbacks = this.roomUpdatedCallbacks.filter(item => item !== callback);
    };
  }

  setRoomInvitedCallback(callback: (room: Room) => void): () => void {
    if (!this.roomInvitedCallbacks.includes(callback)) {
      this.roomInvitedCallbacks.push(callback);
    }
    return () => {
      this.roomInvitedCallbacks = this.roomInvitedCallbacks.filter(item => item !== callback);
    };
  }

  setRoomLeftCallback(callback: (roomId: string) => void): () => void {
    if (!this.roomLeftCallbacks.includes(callback)) {
      this.roomLeftCallbacks.push(callback);
    }
    return () => {
      this.roomLeftCallbacks = this.roomLeftCallbacks.filter(item => item !== callback);
    };
  }

  setNewMessagesCallback(callback: (roomId: string, messages: Message[]) => void): () => void {
    if (!this.newMessagesCallbacks.includes(callback)) {
      this.newMessagesCallbacks.push(callback);
    }
    return () => {
      this.newMessagesCallbacks = this.newMessagesCallbacks.filter(item => item !== callback);
    };
  }

  clearAllCallbacks(): void {
    this.syncSuccessCallbacks = [];
    this.syncErrorCallbacks = [];
    this.roomUpdatedCallbacks = [];
    this.roomInvitedCallbacks = [];
    this.roomLeftCallbacks = [];
    this.newMessagesCallbacks = [];
  }

  async start(): Promise<void> {
    if (this.isRunning) {
      return;
    }

    this.isRunning = true;
    this.syncTask = this.syncLoop();
  }

  async stop(): Promise<void> {
    this.isRunning = false;
    if (this.syncTask) {
      await this.syncTask;
      this.syncTask = null;
    }
  }

  private async syncLoop(): Promise<void> {
    while (this.isRunning) {
      try {
        await this.performSync();
      } catch (error) {
        this.logger.error('Sync error:', error);
        this.notifySyncError(error);
        await this.delay(5000);
      }
    }
  }

  private async performSync(): Promise<void> {
    const session = this.authManager.getSession();
    if (!session) {
      throw new Error('No session');
    }

    const request: SyncRequest = {
      timeout: this.isInitialSync ? INITIAL_SYNC_TIMEOUT : this.syncTimeout
    };

    if (session.nextBatch) {
      request.since = session.nextBatch;
    }

    request.full_state = this.isInitialSync;

    const response = await this.httpClient.get<SyncResponse>('/sync', request as Record<string, string>);

    if (this.authManager.getSession() !== session || !response.next_batch) {
      throw new Error('Invalid sync response or session changed');
    }
    await this.processSyncResponse(response, session);
    if (this.authManager.getSession() !== session) {
      throw new Error('Session changed during sync');
    }
    await this.authManager.updateNextBatch(response.next_batch);

    if (this.isInitialSync) {
      this.isInitialSync = false;
    }

    this.notifySyncSuccess();
  }

  private async processSyncResponse(response: SyncResponse, session: Session): Promise<void> {
    if (response.rooms) {
      if (response.rooms.join) {
        const joinEntries = Object.entries(response.rooms.join);
        for (let i = 0; i < joinEntries.length; i++) {
          const entry = joinEntries[i];
          await this.processJoinedRoom(entry[0], entry[1], session);
        }
      }

      if (response.rooms.invite) {
        const inviteEntries = Object.entries(response.rooms.invite);
        const currentUserId = this.authManager.getSession()?.userId || '';
        for (let i = 0; i < inviteEntries.length; i++) {
          const entry = inviteEntries[i];
          const roomId = entry[0];
          const invitedRoom = entry[1];
          const room = new Room(roomId);
          room.myMembership = 'invite';
          const inviteState = invitedRoom.invite_state?.events || [];
          RoomStateParser.applyStateEvents(room, inviteState, currentUserId);
          await this.localDatabase.saveRoom(room);
          this.notifyRoomInvited(room);
        }
      }

      if (response.rooms.leave) {
        const leaveEntries = Object.entries(response.rooms.leave);
        for (let i = 0; i < leaveEntries.length; i++) {
          const entry = leaveEntries[i];
          const leftRoomId = entry[0];
          this.checkSession(session);
          await this.localDatabase.deleteRoom(leftRoomId);
          this.checkSession(session);
          this.notifyRoomLeft(leftRoomId);
        }
      }
    }

    if (response.presence?.events) {
      await this.eventProcessor.processPresenceEvents(response.presence.events);
    }

    if (response.account_data?.events) {
      await this.eventProcessor.processAccountDataEvents(response.account_data.events);
    }

    if (response.to_device?.events) {
      await this.eventProcessor.processToDeviceEvents(response.to_device.events);
    }
  }

  private checkSession(session: Session): void {
    if (this.authManager.getSession() !== session) {
      throw new Error('Session changed during sync');
    }
  }

  private async processJoinedRoom(roomId: string, roomState: RoomState, session: Session): Promise<void> {
    this.checkSession(session);
    // Incremental sync omits unchanged state such as room names and tags.
    const room: Room = this.isInitialSync ? new Room(roomId) :
      (await this.localDatabase.getRoom(roomId)) || new Room(roomId);
    room.myMembership = 'join';

    if (roomState.summary) {
      if (roomState.summary.joined_member_count !== undefined) {
        room.memberCount = roomState.summary.joined_member_count;
      }
      if (roomState.summary.invited_member_count !== undefined) {
        room.memberCount = roomState.summary.invited_member_count;
      }
    }

    const stateEvents = roomState.state?.events || [];
    const currentUserId = this.authManager.getSession()?.userId || '';
    RoomStateParser.applyStateEvents(room, stateEvents, currentUserId);

    if (roomState.timeline?.events && roomState.timeline.events.length > 0) {
      const lastEvent = roomState.timeline.events[roomState.timeline.events.length - 1];
      room.lastEvent = lastEvent;
      room.lastEventTime = lastEvent?.origin_server_ts;
    }

    if (roomState.unread_notifications) {
      room.unreadCount = roomState.unread_notifications.notification_count;
      room.highlightCount = roomState.unread_notifications.highlight_count;
    }

    if (roomState.account_data?.events) {
      for (const event of roomState.account_data.events) {
        if (event.type === 'm.tag') {
          const content = event.content as Record<string, object>;
          const tagsContent = content['tags'];
          if (tagsContent && typeof tagsContent === 'object') {
            const tags: Record<string, TagInfo> = {};
            const tagObj = tagsContent as Record<string, object>;
            const tagKeys = Object.keys(tagObj);
            for (let i = 0; i < tagKeys.length; i++) {
              const tagName = tagKeys[i];
              const tagData = tagObj[tagName];
              if (tagData && typeof tagData === 'object') {
                const tagDataObj = tagData as Record<string, object>;
                const orderVal = tagDataObj['order'];
                tags[tagName] = {
                  order: typeof orderVal === 'number' ? orderVal : undefined
                };
              }
            }
            room.tags = tags;
            this.logger.info(`SyncManager: Room ${roomId} has tags: ${Object.keys(tags).join(', ')}`);
          }
        }
      }
    }

    await this.localDatabase.saveRoom(room);

    if (roomState.timeline?.events) {
      const currentUserId = this.authManager.getSession()?.userId || '';
      const messages: Message[] = [];

      for (let i = 0; i < roomState.timeline.events.length; i++) {
        const event = roomState.timeline.events[i];
        if (this.isMessageEvent(event)) {
          const message: Message = Message.fromEvent(event, currentUserId);
          message.roomId = roomId;
          messages.push(message);
        }
      }

      if (messages.length > 0) {
        this.checkSession(session);
        await this.localDatabase.saveMessages(messages);
        this.checkSession(session);
        this.notifyNewMessages(roomId, messages);
      }
    }

    this.notifyRoomUpdated(room);
  }

  private isMessageEvent(event: Event): boolean {
    return event.type === 'm.room.message' ||
      event.type === 'm.room.encrypted' ||
      event.type === 'm.sticker' ||
      event.type === 'm.room.redaction';
  }

  private notifySyncSuccess(): void {
    this.logger.info(`SyncManager: notifySyncSuccess called, callbacks count:', ${this.syncSuccessCallbacks.length}`);
    for (const callback of this.syncSuccessCallbacks) {
      try {
        this.logger.info('SyncManager: calling syncSuccessCallback');
        callback();
        this.logger.info('SyncManager: syncSuccessCallback completed');
      } catch (error) {
        this.logger.error('Sync callback error:', error);
      }
    }
  }

  private notifySyncError(error: Error): void {
    this.logger.info(`SyncManager: notifySyncError called, callbacks count: ${this.syncErrorCallbacks.length} `);
    for (const callback of this.syncErrorCallbacks) {
      try {
        callback(error);
      } catch (err) {
        this.logger.error('Sync callback error:', err);
      }
    }
  }

  private notifyRoomUpdated(room: Room): void {
    for (const callback of this.roomUpdatedCallbacks) {
      try {
        callback(room);
      } catch (error) {
        this.logger.error('Sync callback error:', error);
      }
    }
  }

  private notifyRoomInvited(room: Room): void {
    for (const callback of this.roomInvitedCallbacks) {
      try {
        callback(room);
      } catch (error) {
        this.logger.error('Sync callback error:', error);
      }
    }
  }

  private notifyRoomLeft(roomId: string): void {
    for (const callback of this.roomLeftCallbacks) {
      try {
        callback(roomId);
      } catch (error) {
        this.logger.error('Sync callback error:', error);
      }
    }
  }

  private notifyNewMessages(roomId: string, messages: Message[]): void {
    for (const callback of this.newMessagesCallbacks) {
      try {
        callback(roomId, messages);
      } catch (error) {
        this.logger.error('Sync callback error:', error);
      }
    }
  }

  private delay(ms: number): Promise<void> {
    return new Promise(resolve => setTimeout(resolve, ms));
  }

  reset(): void {
    this.isRunning = false;
    this.isInitialSync = true;
    this.syncTask = null;
  }
}
