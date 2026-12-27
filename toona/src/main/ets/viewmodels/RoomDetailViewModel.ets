import { Message, MessageStatus } from '../models/DataModels';
import { IMessageSender, ReplyQuoteData } from '../services/MessageSender';
import { IMessageManager } from '../services/MessageManager';
import { IShareManager } from '../services/ShareManager';
import { IMediaActionHandler, MediaSendType } from '../services/MediaActionHandler';
import { IRoomMetadataLoader, MemberPresence, RoomTopicResult } from '../services/RoomMetadataLoader';
import { IRoomManager, MessagePage } from '../services/RoomManager';
import { ISyncManager } from '../services/SyncManager';
import { media } from '@kit.MediaKit';
import { AppLogger } from '../utils/AppLogger';
import { ToastUtils } from '../utils/ToastUtils';
import { getReplySenderName } from '../utils/MessageFormatter';
import { mergeMessages, refreshTimeline, visibleMessages } from '../utils/Timeline';

const logger = AppLogger.getLogger('RoomDetailViewModel');

export interface RoomDetailDeps {
  roomManager: IRoomManager;
  messageSender: IMessageSender;
  messageManager: IMessageManager;
  syncManager: ISyncManager;
  shareManager: IShareManager;
  mediaActionHandler: IMediaActionHandler;
  metadataLoader: IRoomMetadataLoader;
}

export interface RoomDetailState {
  messages: Message[];
  isLoading: boolean;
  historyFailed: boolean;
  previewVisible: boolean;
  typingUsers: string[];
  memberPresences: MemberPresence[];
  roomTopic: string;
  roomName: string;
  hasMoreMessages: boolean;
  isLoadingMore: boolean;
  isRecording: boolean;
  replyQuote: ReplyQuoteData | null;
  editingMessage: Message | null;
  editText: string;
  inputText: string;
  selectedMessage: Message | null;
}

export type StateChangeCallback = (state: RoomDetailState) => void;

export type LeaveRoomCallback = () => void;

export type CopyMessageCallback = (text: string) => void;

export class RoomDetailViewModel {
  private roomId: string;
  private historyToken: string = '';
  private historyRequest: number = 0;
  private preview: Message[] = [];
  private removed: Set<string> = new Set<string>();
  private subscriptions: Array<() => void> = [];
  private initialRoomName: string;
  private userId: string;
  private homeserver: string;
  private roomManager: IRoomManager;
  private messageSender: IMessageSender;
  private messageManager: IMessageManager;
  private syncManager: ISyncManager;
  private shareManager: IShareManager;
  private mediaHandler: IMediaActionHandler;
  private metadataLoader: IRoomMetadataLoader;
  private presenceInterval: number = 0;
  private leaveRoomCallback: LeaveRoomCallback | null = null;
  private onStateChanged: StateChangeCallback | null = null;
  private onCopyMessage: CopyMessageCallback | null = null;

  private state: RoomDetailState = {
    messages: [],
    isLoading: true,
    historyFailed: false,
    previewVisible: false,
    typingUsers: [],
    memberPresences: [],
    roomTopic: '',
    roomName: '',
    hasMoreMessages: false,
    isLoadingMore: false,
    isRecording: false,
    replyQuote: null,
    editingMessage: null,
    editText: '',
    inputText: '',
    selectedMessage: null
  };

  constructor(roomId: string, roomName: string, userId: string, homeserver: string, deps: RoomDetailDeps) {
    this.roomId = roomId;
    this.initialRoomName = roomName;
    this.userId = userId;
    this.homeserver = homeserver;
    this.state.roomName = roomName;
    this.roomManager = deps.roomManager;
    this.messageSender = deps.messageSender;
    this.messageManager = deps.messageManager;
    this.syncManager = deps.syncManager;
    this.shareManager = deps.shareManager;
    this.mediaHandler = deps.mediaActionHandler;
    this.metadataLoader = deps.metadataLoader;
  }

  setOnStateChanged(callback: StateChangeCallback): void {
    this.onStateChanged = callback;
  }

  setLeaveRoomCallback(callback: LeaveRoomCallback): void {
    this.leaveRoomCallback = callback;
  }

  setOnCopyMessage(callback: CopyMessageCallback): void {
    this.onCopyMessage = callback;
  }

  private notifyStateChanged(): void {
    if (this.onStateChanged) {
      this.onStateChanged(this.state);
    }
  }

  initialize(): void {
    this.loadRoomTopic();
    this.loadMessages();
    this.loadMemberPresences();

    const self = this;
    this.presenceInterval = setInterval(() => {
      self.loadMemberPresences();
      self.checkTypingUsers();
    }, 30000) as number;

    this.subscriptions.push(this.syncManager.setRoomLeftCallback((leftRoomId: string) => {
      if (leftRoomId === self.roomId && self.leaveRoomCallback) {
        self.leaveRoomCallback();
      }
    }));

    this.subscriptions.push(this.syncManager.setNewMessagesCallback((msgRoomId: string, messages: Message[]) => {
      if (msgRoomId === self.roomId) {
        const incoming: Message[] = visibleMessages(messages, self.removed);
        const current: Message[] = self.removed.size > 0 ?
          visibleMessages(self.state.messages, self.removed) : self.state.messages;
        self.state.messages = mergeMessages(current, incoming, false);
        self.notifyStateChanged();
        self.checkTypingUsers();
      }
    }));
  }

  destroy(): void {
    this.historyRequest++;
    for (const unsubscribe of this.subscriptions) {
      unsubscribe();
    }
    this.subscriptions = [];
    this.onStateChanged = null;
    if (this.presenceInterval) {
      clearInterval(this.presenceInterval);
    }
    this.metadataLoader.cleanup(this.roomId);
  }

  getRoomId(): string {
    return this.roomId;
  }

  getUserId(): string {
    return this.userId;
  }

  getState(): RoomDetailState {
    return this.state;
  }

  private async showPreview(request: number): Promise<void> {
    try {
      const messages: Message[] = await this.roomManager.readTimeline(this.roomId);
      if (request !== this.historyRequest || messages.length === 0) {
        return;
      }
      this.preview = visibleMessages(messages, this.removed);
      if (this.preview.length === 0) {
        return;
      }
      this.state.messages = mergeMessages(this.state.messages, this.preview, true);
      this.state.previewVisible = true;
      this.state.isLoading = false;
      this.notifyStateChanged();
    } catch (error) {
      logger.warn('Local preview unavailable');
    }
  }

  async loadMessages(): Promise<void> {
    const request: number = ++this.historyRequest;
    this.state.historyFailed = false;
    this.state.isLoading = this.state.messages.length === 0;
    this.notifyStateChanged();
    if (this.state.isLoading) {
      this.showPreview(request);
    }
    try {
      const page: MessagePage = await this.roomManager.getMessagePage(this.roomId, 50);
      if (request !== this.historyRequest) {
        return;
      }
      this.historyRequest++;
      const fresh: Message[] = visibleMessages(page.messages, this.removed).reverse();
      this.state.messages = refreshTimeline(visibleMessages(this.state.messages, this.removed), this.preview, fresh);
      this.preview = [];
      this.state.previewVisible = false;
      this.historyToken = page.end || '';
      this.state.hasMoreMessages = !!this.historyToken;
    } catch (error) {
      if (request !== this.historyRequest) {
        return;
      }
      this.state.historyFailed = true;
      const errMsg: string = error instanceof Error ? error.message : String(error);
      logger.error('Failed to load messages: ' + errMsg);
      this.state.hasMoreMessages = false;
    }
    this.state.isLoading = false;
    this.notifyStateChanged();
  }

  private prependPage(page: MessagePage): void {
    const older: Message[] = visibleMessages(page.messages, this.removed).reverse();
    this.state.messages = mergeMessages(visibleMessages(this.state.messages, this.removed), older, true);
    this.state.hasMoreMessages = !!page.end && page.end !== this.historyToken;
    this.historyToken = page.end || '';
  }

  async loadMoreMessages(): Promise<void> {
    if (this.state.isLoadingMore || !this.state.hasMoreMessages) {
      return;
    }
    this.state.isLoadingMore = true;
    this.notifyStateChanged();
    try {
      if (!this.historyToken) {
        return;
      }
      const page: MessagePage = await this.roomManager.getMessagePage(this.roomId, 50, this.historyToken);
      this.prependPage(page);
    } catch (error) {
      const errMsg: string = error instanceof Error ? error.message : String(error);
      logger.error('Failed to load more messages: ' + errMsg);
    } finally {
      this.state.isLoadingMore = false;
      this.notifyStateChanged();
    }
  }

  async loadMemberPresences(): Promise<void> {
    this.state.memberPresences = await this.metadataLoader.loadMemberPresences(this.roomId);
    this.notifyStateChanged();
  }

  async loadRoomTopic(): Promise<void> {
    const result: RoomTopicResult = await this.metadataLoader.loadRoomTopic(this.roomId);
    this.state.roomTopic = result.roomTopic;
    if (this.initialRoomName === '聊天室' && result.roomName) {
      this.state.roomName = result.roomName;
    }
    this.notifyStateChanged();
  }

  async checkTypingUsers(): Promise<void> {
    this.state.typingUsers = await this.metadataLoader.checkTypingUsers(this.roomId);
    this.notifyStateChanged();
  }

  onInputChange(text: string): void {
    this.state.inputText = text;
    this.metadataLoader.onInputChange(text, this.roomId);
  }

  async sendMessage(): Promise<void> {
    if (!this.state.inputText.trim()) {
      return;
    }

    const messageText: string = this.state.inputText.trim();
    this.state.inputText = '';

    this.metadataLoader.stopTyping(this.roomId);

    const msgContent: Record<string, string | object> = {
      'msgtype': 'm.text',
      'body': messageText
    };

    if (this.state.replyQuote) {
      const inReplyTo: Record<string, string> = { 'event_id': this.state.replyQuote.eventId };
      const relatesTo: Record<string, string | object> = { 'm.in_reply_to': inReplyTo };
      msgContent['m.relates_to'] = relatesTo as object;
      const reference: Record<string, string> = { 'event_id': this.state.replyQuote.eventId, 'sender': this.state.replyQuote.sender };
      msgContent['m.reference'] = reference as object;
    }

    const tempMessage: Message = Message.createPendingMessage(this.roomId, msgContent);
    tempMessage.timestamp = Date.now();
    tempMessage.sender = this.userId;
    tempMessage.replyEventId = this.state.replyQuote?.eventId;
    this.state.messages = this.state.messages.concat(tempMessage);

    const replyQuoteData: ReplyQuoteData | null = this.state.replyQuote;
    this.state.replyQuote = null;
    this.notifyStateChanged();

    try {
      const eventId: string = await this.messageSender.sendText(this.roomId, messageText, replyQuoteData);
      const index: number = this.state.messages.findIndex((m: Message) => m.eventId === tempMessage.eventId);
      if (index >= 0) {
        if (this.state.messages.some((item: Message) => item.eventId === eventId)) {
          this.state.messages = this.state.messages.filter((item: Message) => item !== tempMessage);
        } else {
          tempMessage.eventId = eventId;
          tempMessage.status = MessageStatus.SENT;
          this.state.messages = this.state.messages.slice();
        }
      }
    } catch (error) {
      const index: number = this.state.messages.findIndex((m: Message) => m.eventId === tempMessage.eventId);
      if (index >= 0) {
        this.state.messages[index].status = MessageStatus.FAILED;
        this.state.messages = this.state.messages.slice();
      }
    }
    this.notifyStateChanged();
  }

  async leaveRoom(): Promise<void> {
    try {
      await this.roomManager.leaveRoom(this.roomId);
      if (this.leaveRoomCallback) {
        this.leaveRoomCallback();
      }
    } catch (error) {
      logger.error('Failed to leave room');
    }
  }

  shareRoom(): void {
    const senderName: string = getReplySenderName(this.state.roomName);
    this.shareManager.shareRoomLink(this.roomId, this.state.roomName, this.homeserver);
  }

  startReply(message: Message): void {
    const quote: ReplyQuoteData = {
      eventId: message.eventId,
      sender: message.sender,
      body: message.getMessageBody()
    };
    this.state.replyQuote = quote;
    this.state.selectedMessage = null;
    this.notifyStateChanged();
  }

  cancelReply(): void {
    this.state.replyQuote = null;
    this.notifyStateChanged();
  }

  copyMessage(message: Message): void {
    if (this.onCopyMessage) {
      this.onCopyMessage(message.getMessageBody());
    }
  }

  shareMessage(message: Message): void {
    const body: string = message.getMessageBody();
    const senderName: string = getReplySenderName(message.sender);
    this.shareManager.shareMessage(body, senderName);
  }

  viewMessageSource(message: Message): void {
    ToastUtils.show('Event ID: ' + message.eventId);
  }

  async deleteMessage(message: Message): Promise<void> {
    if (!message.eventId || message.eventId.startsWith('temp_')) {
      const index: number = this.state.messages.findIndex((m: Message) => m.eventId === message.eventId);
      if (index >= 0) {
        this.state.messages = this.state.messages.filter((item: Message) => item.eventId !== message.eventId);
      }
      this.state.selectedMessage = null;
      this.notifyStateChanged();
      return;
    }

    try {
      await this.messageManager.deleteMessage(this.roomId, message.eventId);
      this.removed.add(message.eventId);
      const index: number = this.state.messages.findIndex((m: Message) => m.eventId === message.eventId);
      if (index >= 0) {
        this.state.messages = this.state.messages.filter((item: Message) => item.eventId !== message.eventId);
      }
      ToastUtils.show('消息已删除');
    } catch (error) {
      const errMsg: string = error instanceof Error ? error.message : String(error);
      logger.error('Failed to delete message: ' + errMsg);
      ToastUtils.show('删除失败');
    }
    this.state.selectedMessage = null;
    this.notifyStateChanged();
  }

  startEdit(message: Message): void {
    this.state.editingMessage = message;
    this.state.editText = message.getMessageBody();
    this.state.selectedMessage = null;
    this.notifyStateChanged();
  }

  async saveEdit(text: string): Promise<void> {
    this.state.editText = text;
    if (!this.state.editingMessage || !this.state.editText.trim()) {
      this.cancelEdit();
      return;
    }

    if (!this.state.editingMessage.eventId || this.state.editingMessage.eventId.startsWith('temp_')) {
      ToastUtils.show('消息尚未发送，无法编辑');
      this.cancelEdit();
      return;
    }

    try {
      await this.messageSender.editMessage(this.roomId, this.state.editingMessage.eventId, this.state.editText.trim());
    } catch (error) {
      const errMsg: string = error instanceof Error ? error.message : String(error);
      logger.error('Failed to edit message: ' + errMsg);
      ToastUtils.show('消息编辑失败');
    }
    this.cancelEdit();
  }

  cancelEdit(): void {
    this.state.editingMessage = null;
    this.state.editText = '';
    this.state.selectedMessage = null;
    this.notifyStateChanged();
  }

  onMessageLongPress(message: Message): void {
    this.state.selectedMessage = message;
    this.notifyStateChanged();
  }

  async sendReaction(emoji: string): Promise<void> {
    if (!this.state.selectedMessage) return;
    ToastUtils.show(' reacted');
    this.state.selectedMessage = null;
    this.notifyStateChanged();
  }

  async sendSticker(stickerUrl: string, stickerBody: string): Promise<void> {
    try {
      await this.messageSender.sendSticker(this.roomId, stickerUrl, stickerBody);
    } catch (error) {
      const errMsg: string = error instanceof Error ? error.message : String(error);
      logger.error('Failed to send sticker: ' + errMsg);
      ToastUtils.show('发送失败');
    }
  }

  async forwardMessage(message: Message): Promise<void> {
    try {
      await this.messageManager.forwardMessage(this.roomId, message.content);
      ToastUtils.show('消息已转发');
    } catch (error) {
      const errMsg: string = error instanceof Error ? error.message : String(error);
      logger.error('Failed to forward message: ' + errMsg);
      ToastUtils.show('转发失败');
    }
    this.state.selectedMessage = null;
    this.notifyStateChanged();
  }

  async pinMessage(message: Message): Promise<void> {
    ToastUtils.show('消息已置顶');
    this.state.selectedMessage = null;
    this.notifyStateChanged();
  }

  async reportMessage(reason: string): Promise<void> {
    if (!this.state.selectedMessage) return;
    ToastUtils.show('举报已提交');
    this.state.selectedMessage = null;
    this.notifyStateChanged();
  }

  async handleSelectImage(): Promise<void> {
    await this.mediaHandler.selectAndUploadImage(this.roomId);
  }

  async startRecording(context: Object): Promise<Object | null> {
    return await this.mediaHandler.startRecording(context);
  }

  async stopRecording(avRecorder: media.AVRecorder, audioPath: string, audioFd: number, send: boolean): Promise<void> {
    try {
      const recordingResult = await this.mediaHandler.stopRecording(avRecorder, audioPath, audioFd);
      if (send && recordingResult) {
        await this.mediaHandler.uploadAndSend(this.roomId, recordingResult.buffer, recordingResult.fileName, recordingResult.buffer.byteLength, MediaSendType.AUDIO);
      }
    } catch (err) {
      const errMsg: string = err instanceof Error ? err.message : String(err);
      logger.error('Failed to stop recording: ' + errMsg);
    }
    this.state.isRecording = false;
    this.notifyStateChanged();
  }

  setRecording(isRecording: boolean): void {
    this.state.isRecording = isRecording;
    this.notifyStateChanged();
  }
}
