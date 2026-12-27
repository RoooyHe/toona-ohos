import { MatrixImage } from './MatrixImage';
import { ToastUtils } from '../../utils/ToastUtils';
import { IMediaManager } from '../../services/MediaManager';

/**
 * Image Viewer Component
 * Fullscreen modal for viewing images with zoom and pan support
 */
@Component
export struct ImageViewer {
  @Prop isVisible: boolean = false;
  @Prop imageUrl: string = '';
  @Prop imageInfo: Record<string, string | object> = {};
  @Prop sender: string = '';
  @Prop timestamp: number = 0;
  mediaManager: IMediaManager | null = null;
  onClose: () => void = () => {};

  @State imageScale: number = 1;
  @State offsetX: number = 0;
  @State offsetY: number = 0;
  private initialScale: number = 1;
  private initialX: number = 0;
  private initialY: number = 0;

  aboutToAppear() {
    this.resetTransform();
  }

  resetTransform() {
    this.imageScale = 1;
    this.offsetX = 0;
    this.offsetY = 0;
  }

  build() {
    Stack() {
      if (this.isVisible) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0, 0, 0, 0.9)')
          .onClick(() => {
            this.onClose();
          });

        Stack() {
          MatrixImage({
            uri: this.imageUrl,
            mediaManager: this.mediaManager
          })
        }
        .width('100%')
        .height('100%')
        .scale({ x: this.imageScale, y: this.imageScale })
        .translate({ x: this.offsetX, y: this.offsetY })
        .gesture(
          PinchGesture()
            .onActionStart(() => {
              this.initialScale = this.imageScale;
            })
            .onActionUpdate((event: GestureEvent) => {
              this.imageScale = Math.max(0.5, Math.min(5, this.initialScale * event.scale));
            })
            .onActionEnd(() => {
              if (this.imageScale < 1) {
                this.imageScale = 1;
                this.offsetX = 0;
                this.offsetY = 0;
              }
            })
        )
        .gesture(
          PanGesture()
            .onActionStart(() => {
              this.initialX = this.offsetX;
              this.initialY = this.offsetY;
            })
            .onActionUpdate((event: GestureEvent) => {
              if (this.imageScale > 1) {
                this.offsetX = this.initialX + event.offsetX;
                this.offsetY = this.initialY + event.offsetY;
              }
            })
            .onActionEnd(() => {
            })
        )

        Row() {
          Column() {
            Text(this.sender || '未知用户')
              .fontSize(14)
              .fontColor(Color.White)
              .fontWeight(FontWeight.Medium);
            Text(this.formatTime(this.timestamp))
              .fontSize(12)
              .fontColor('#999999')
              .margin({ top: 2 });
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1);

          Button('✕')
            .fontSize(18)
            .backgroundColor('rgba(255, 255, 255, 0.2)')
            .fontColor(Color.White)
            .width(36)
            .height(36)
            .borderRadius(18)
            .onClick(() => {
              this.onClose();
            });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 40, bottom: 16 })
        .position({ x: 0, y: 0 });

        Row() {
          Button('Download')
            .fontSize(14)
            .backgroundColor('rgba(255, 255, 255, 0.2)')
            .fontColor(Color.White)
            .borderRadius(6)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .onClick(() => {
              this.downloadImage();
            });

          Blank();

          Button('放大')
            .fontSize(14)
            .backgroundColor('rgba(255, 255, 255, 0.2)')
            .fontColor(Color.White)
            .borderRadius(6)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .onClick(() => {
              this.imageScale = Math.min(5, this.imageScale + 0.5);
            });

          Button('缩小')
            .fontSize(14)
            .backgroundColor('rgba(255, 255, 255, 0.2)')
            .fontColor(Color.White)
            .borderRadius(6)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .margin({ left: 8 })
            .onClick(() => {
              this.imageScale = Math.max(1, this.imageScale - 0.5);
              if (this.imageScale === 1) {
                this.resetTransform();
              }
            });

          Button('复位')
            .fontSize(14)
            .backgroundColor('rgba(255, 255, 255, 0.2)')
            .fontColor(Color.White)
            .borderRadius(6)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .margin({ left: 8 })
            .onClick(() => {
              this.resetTransform();
            });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 16, bottom: 40 })
        .position({ x: 0, y: '100%' })
        .translate({ x: 0, y: -80 });
      }
    }
    .width('100%')
    .height('100%');
  }

  formatTime(timestamp: number): string {
    if (!timestamp) {
      return '';
    }
    const date = new Date(timestamp);
    return date.toLocaleString('zh-CN', {
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit'
    });
  }

  downloadImage() {
    try {
      // In a real implementation, this would download the image to device storage
      ToastUtils.show('Image download started');
    } catch (error) {
      ToastUtils.show('Download failed');
    }
  }
}
