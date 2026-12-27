import { chatPalette, ChatPalette, feedbackDuration } from '../../utils/ChatTheme';

@Component
export struct MessageInputBar {
  @Prop inputText: string = '';
  @Prop isRecording: boolean = false;
  onVoiceClick: (event: TouchEvent) => void = () => {};
  onInputChange: (text: string) => void = () => {};
  onSendMessage: () => void = () => {};
  onPickImage: () => void = () => {};
  @StorageProp('colorModeType') mode: string = 'light';
  @StorageProp('systemColorMode') systemMode: number = -1;

  get colors(): ChatPalette {
    return chatPalette(this.mode, this.systemMode);
  }

  build() {
    Row({ space: 4 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.mic'))
          .fontSize(22)
          .fontColor([this.isRecording ? this.colors.onAccent : this.colors.ink])
      }
      .width(44).height(44)
      .backgroundColor(this.isRecording ? this.colors.accent : Color.Transparent)
      .animation({ duration: feedbackDuration, curve: Curve.EaseOut })
      .accessibilityText('按住录音，松开发送')
      .onTouch((event: TouchEvent) => this.onVoiceClick(event))

      if (this.isRecording) {
        Text('正在录音，松开发送')
          .fontSize(15).fontColor(this.colors.accent)
          .layoutWeight(1).textAlign(TextAlign.Center)
      } else {
        TextInput({ placeholder: '输入消息', text: this.inputText })
          .fontSize(16)
          .fontColor(this.colors.ink)
          .caretColor(this.colors.accent)
          .placeholderColor(this.colors.muted)
          .backgroundColor(this.colors.field)
          .borderRadius(22)
          .padding({ left: 16, right: 12 })
          .height(44)
          .layoutWeight(1)
          .enterKeyType(EnterKeyType.Send)
          .onChange((value: string) => this.onInputChange(value))
          .onSubmit(() => {
            if (this.inputText.trim()) {
              this.onSendMessage();
            }
          })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.picture')).fontSize(22).fontColor([this.colors.ink])
        }
        .width(44).height(44).backgroundColor(Color.Transparent)
        .accessibilityText('选择图片')
        .onClick(() => this.onPickImage())
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_up')).fontSize(22).fontWeight(FontWeight.Bold)
            .fontColor([this.inputText.trim() ? this.colors.onAccent : this.colors.muted])
        }
        .width(44).height(44)
        .backgroundColor(this.inputText.trim() ? this.colors.accent : this.colors.field)
        .animation({ duration: feedbackDuration, curve: Curve.EaseOut })
        .accessibilityText('发送消息')
        .enabled(this.inputText.trim().length > 0)
        .onClick(() => this.onSendMessage())
      }
    }
    .width('100%')
    .padding({ left: 6, right: 10, top: 10, bottom: 10 })
    .backgroundColor(this.colors.surface)
    .border({ width: { top: 0.5 }, color: this.colors.line })
  }
}
