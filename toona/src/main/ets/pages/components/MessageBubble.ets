import media from '@ohos.multimedia.media';
import { Message, MessageStatus } from '../../models/DataModels';
import { IMediaManager } from '../../services/MediaManager';
import { AppLogger } from '../../utils/AppLogger';
import { ToastUtils } from '../../utils/ToastUtils';
import { chatPalette, ChatPalette, avatarInitial, avatarTone } from '../../utils/ChatTheme';
import { formatTime } from '../../utils/MessageFormatter';
import { MatrixImage } from './MatrixImage';

const logger = AppLogger.getLogger('MessageBubble');

@Component
export struct MessageBubble {
  @Prop message: Message;
  @Prop groupStart: boolean = true;
  @Prop isOutgoing: boolean = false;
  @State isPlaying: boolean = false;
  @State playProgress: number = 0;
  private durationMs: number = 0;
  private avPlayer: media.AVPlayer | null = null;
  mediaManager: IMediaManager | null = null;
  onOpenImage: (message: Message) => void = () => {};
  onOpenFile: (message: Message) => void = () => {};
  onLongPress: (message: Message) => void = () => {};
  @StorageProp('colorModeType') mode: string = 'light';
  @StorageProp('systemColorMode') systemMode: number = -1;

  get colors(): ChatPalette {
    return chatPalette(this.mode, this.systemMode);
  }

  aboutToAppear(): void {
    const info: Record<string, Object> = this.message.content?.['info'] as Record<string, Object>;
    if (info && typeof info['duration'] === 'number') {
      this.durationMs = info['duration'] as number;
    }
  }

  aboutToDisappear(): void {
    this.avPlayer?.release();
    this.avPlayer = null;
  }

  async togglePlayVoice() {
    if (this.isPlaying && this.avPlayer) {
      await this.avPlayer.stop();
      this.isPlaying = false;
      this.playProgress = 0;
      return;
    }

    try {
      if (!this.avPlayer) {
        this.avPlayer = await media.createAVPlayer();
        this.setupPlayerListeners();
      } else {
        await this.avPlayer.reset();
      }

      const mxcUrl = this.message.content['url'] as string;
      const httpUrl = this.mediaManager!.getHttpUrl(mxcUrl);

      this.isPlaying = true;
      this.playProgress = 0;

      this.avPlayer.url = httpUrl;

    } catch (err) {
      logger.error('播放失败:', err);
      this.isPlaying = false;
      ToastUtils.show('语音播放失败');
    }
  }
  private setupPlayerListeners() {
    if (!this.avPlayer) {
      return;
    }
    const self = this;

    this.avPlayer.on('stateChange', async (state: string) => {
      switch (state) {
        case 'initialized':
          await self.avPlayer?.prepare();
          break;
        case 'prepared':
          await self.avPlayer?.play();
          break;
        case 'completed':
          self.isPlaying = false;
          self.playProgress = 0;
          await self.avPlayer?.stop();
          break;
        case 'stopped':
          self.isPlaying = false;
          break;
        case 'error':
          logger.error('播放器报错');
          self.isPlaying = false;
          break;
      }
    });
    this.avPlayer.on('timeUpdate', (time: number) => {
      if (self.durationMs > 0) {
        self.playProgress = time / self.durationMs;
      }
    });
  }

  @Builder
  body() {
    if (this.message.isEncryptedMessage()) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.lock')).fontSize(17).fontColor([this.colors.muted])
        Text('暂时无法解密此消息').fontSize(14).fontColor(this.colors.ink)
      }.padding(12)
    } else if (this.message.isImageMessage()) {
      Stack() {
        MatrixImage({
          uri: this.message.content['url'] as string,
          thumbnail: true,
          mediaManager: this.mediaManager,
          onOpen: () => this.onOpenImage(this.message)
        })
      }.width(206).aspectRatio(1).clip(true).borderRadius(15)
    } else if (this.message.getMessageType() === 'm.audio') {
      Row({ space: 10 }) {
        SymbolGlyph(this.isPlaying ? $r('sys.symbol.waveform') : $r('sys.symbol.play_fill'))
          .fontSize(18).fontColor([this.colors.accent])
        Progress({ value: this.playProgress * 100, total: 100, type: ProgressType.Linear })
          .width(70).color(this.colors.accent).backgroundColor(this.colors.line)
        Text(this.durationMs > 0 ? Math.ceil(this.durationMs / 1000).toString() + ' 秒' : '语音')
          .fontSize(14).fontColor(this.colors.ink)
      }
      .constraintSize({ minHeight: 48 })
      .padding({ left: 14, right: 14 })
      .accessibilityText(this.isPlaying ? '停止播放语音' : '播放语音')
      .onClick(() => { this.togglePlayVoice(); })
    } else if (this.message.isFileMessage()) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.doc_text')).fontSize(24).fontColor([this.colors.accent])
        Text(this.message.getMessageBody() || '文件').fontSize(15).fontColor(this.colors.ink)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
      }.width(220).padding(14).onClick(() => this.onOpenFile(this.message))
    } else {
      Text(this.message.getMessageBody() || '暂不支持此消息类型')
        .fontSize(16)
        .fontColor(this.isOutgoing ? this.colors.onOutgoing : this.colors.ink)
        .wordBreak(WordBreak.BREAK_WORD)
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    }
  }

  build() {
    Row({ space: 8 }) {
      if (!this.isOutgoing) {
        if (this.groupStart) {
          Text(avatarInitial(this.message.sender))
            .width(32).height(32).borderRadius(16)
            .backgroundColor(avatarTone(this.message.sender, this.colors))
            .fontColor(this.colors.ink).fontWeight(FontWeight.Medium).fontSize(14)
            .textAlign(TextAlign.Center)
        } else {
          Row().width(32)
        }
      }
      Column() {
        if (this.groupStart && !this.isOutgoing) {
          Text(this.message.sender || '未知发送者')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor(this.colors.muted).fontSize(12).fontWeight(FontWeight.Medium)
            .margin({ left: 3, bottom: 5 })
        }
        Column() {
          if (this.message.replyEventId && !this.message.isEncryptedMessage()) {
            Text('回复消息').fontSize(12).fontColor(this.colors.accent)
              .border({ width: { left: 2 }, color: this.colors.accent })
              .padding({ left: 8 }).margin({ top: 10, left: 12, bottom: 3 })
          }
          this.body()
        }
        .alignItems(HorizontalAlign.Start)
        .backgroundColor(this.isOutgoing ? this.colors.outgoing : this.colors.surface)
        .borderRadius({ topLeft: !this.isOutgoing && this.groupStart ? 5 : 17,
          topRight: this.isOutgoing && this.groupStart ? 5 : 17, bottomLeft: 17, bottomRight: 17 })
        .clip(true)
        .onClick(() => {
          if (!this.message.isFileMessage() && !this.message.isImageMessage() && this.message.getMessageType() !== 'm.audio') {
            this.onLongPress(this.message);
          }
        })
        .gesture(LongPressGesture().onAction(() => this.onLongPress(this.message)))
        Row({ space: 6 }) {
          if (this.message.status === MessageStatus.FAILED) {
            Text('发送失败').fontColor(this.colors.danger).fontSize(12)
          } else if (this.message.status === MessageStatus.SENDING) {
            Text('发送中').fontColor(this.colors.muted).fontSize(12)
          }
          Text(formatTime(this.message.timestamp)).fontSize(12).fontColor(this.colors.muted)
          if (this.isOutgoing && this.message.status === MessageStatus.SENT) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(13).fontColor([this.colors.accent])
              .accessibilityText('已发送')
          }
        }.margin({ left: 4, right: 4, top: 3 })
      }
      .constraintSize({ maxWidth: '79%' })
      .alignItems(this.isOutgoing ? HorizontalAlign.End : HorizontalAlign.Start)
    }
    .width('100%')
    .justifyContent(this.isOutgoing ? FlexAlign.End : FlexAlign.Start)
    .alignItems(VerticalAlign.Top)
    .padding({ top: this.groupStart ? 12 : 4, bottom: 2 })
  }
}
