import { image } from '@kit.ImageKit';
import { IMediaManager } from '../../services/MediaManager';

@Component
export struct MatrixImage {
  @Prop @Watch('load') uri: string = '';
  @Prop thumbnail: boolean = false;
  mediaManager: IMediaManager | null = null;
  onOpen: () => void = () => {};
  @State private bitmap: image.PixelMap | undefined = undefined;
  @State private failed: boolean = false;
  private generation: number = 0;

  aboutToAppear(): void {
    this.load();
  }

  aboutToDisappear(): void {
    this.generation++;
    this.clearBitmap();
  }

  private clearBitmap(): void {
    const previous: image.PixelMap | undefined = this.bitmap;
    this.bitmap = undefined;
    previous?.release();
  }

  private async load(): Promise<void> {
    const request: number = ++this.generation;
    this.clearBitmap();
    this.failed = false;
    try {
      if (!this.mediaManager || !this.uri) {
        throw new Error('Missing image source');
      }
      const bitmap: image.PixelMap = await this.mediaManager.loadImage(this.uri, this.thumbnail);
      if (request !== this.generation) {
        await bitmap.release();
        return;
      }
      this.bitmap = bitmap;
    } catch (error) {
      if (request === this.generation) {
        this.failed = true;
      }
    }
  }

  build() {
    Stack() {
      if (this.bitmap) {
        Image(this.bitmap)
          .width('100%')
          .height('100%')
          .objectFit(this.thumbnail ? ImageFit.Cover : ImageFit.Contain)
          .onClick(() => this.onOpen())
      } else if (this.failed) {
        Button('重新加载图片')
          .fontSize(13)
          .onClick(() => {
            this.load();
          })
      } else {
        LoadingProgress().width(32).height(32)
      }
    }
    .width('100%')
    .height('100%')
  }
}
