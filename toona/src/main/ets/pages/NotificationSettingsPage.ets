import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { ServiceLocator } from '../services/ServiceLocator';
import { getThemeColors } from '../utils/ThemeManager';
import { ToastUtils } from '../utils/ToastUtils';
import { NotificationSettingsViewModel } from '../viewmodels/NotificationSettingsViewModel';

@Builder
export function NotificationSettingsPageBuilder(name: string, param: Object) {
  NotificationSettingsPage()
}

@Component
struct NotificationSettingsPage {
  @State private url: string = '';
  @State private registered: string = '';
  @State private status: string = '正在读取设置…';
  @State private busy: boolean = false;
  @State private muted: string[] = [];
  @State private rulesFailed: boolean = false;
  @State private expanded: boolean = false;
  private edited: boolean = false;
  private pathStack: NavPathStack = new NavPathStack();
  private vm: NotificationSettingsViewModel = new NotificationSettingsViewModel(ServiceLocator.getPushManager());

  aboutToAppear(): void {
    this.vm.onChange = (gateway: string, status: string, busy: boolean, rooms: string[], failed: boolean) => {
      this.registered = gateway;
      if (!this.edited) {
        this.url = gateway;
      }
      this.status = status;
      this.busy = busy;
      this.muted = rooms;
      this.rulesFailed = failed;
    };
    this.vm.loadMuted();
  }

  private contextForNotifications(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          Row() {
            Button('返回').onClick(() => { this.pathStack.pop(); })
            Text('通知设置').fontSize(20).fontWeight(FontWeight.Medium)
              .fontColor(getThemeColors().text).margin({ left: 16 })
          }.width('100%')
          Divider()
          Text('此设备的后台推送').fontSize(17).fontWeight(FontWeight.Medium).fontColor(getThemeColors().text)
          Text(this.status).fontColor(getThemeColors().textSecondary).fontSize(14)
          TextInput({ text: this.url, placeholder: 'https://push.example.org' })
            .enabled(!this.busy)
            .onChange((value: string) => {
              this.edited = true;
              this.url = value;
            })
          Text('仅填写你信任的自托管网关。Matrix 服务器会向它发送设备令牌、房间和事件标识、未读计数等信息。通知不包含聊天正文。')
            .fontSize(13).fontColor(getThemeColors().textSecondary).lineHeight(20)
          Button(this.registered ? '更新推送注册' : '启用推送')
            .width('100%').backgroundColor(getThemeColors().primary)
            .enabled(!this.busy && this.url.trim().length > 0)
            .onClick(() => { this.vm.save(this.url, this.contextForNotifications(), false); })
          if (this.registered) {
            Button('关闭此设备推送').width('100%').enabled(!this.busy)
              .onClick(() => { this.vm.save('', this.contextForNotifications(), true); })
          }
          Button('系统通知、声音与振动').width('100%')
            .onClick(() => {
              notificationManager.openNotificationSettings(this.contextForNotifications()).catch(() => {
                ToastUtils.show('请在系统设置中管理 Toona 通知');
              });
            })
          Divider()
          if (this.rulesFailed) {
            Button('重新读取静音设置').onClick(() => { this.vm.loadMuted(); })
          } else {
            Text('已静音房间（' + this.muted.length.toString() + '）')
              .fontSize(16).fontColor(getThemeColors().text)
              .onClick(() => { this.expanded = !this.expanded; })
            if (this.expanded) {
              ForEach(this.muted, (room: string) => {
                Row({ space: 8 }) {
                  Text(room).layoutWeight(1).fontColor(getThemeColors().text)
                  Button('取消静音').onClick(() => { this.vm.unmute(room); })
                }.width('100%')
              }, (room: string) => room)
            }
          }
        }.width('100%').padding(20).alignItems(HorizontalAlign.Start)
      }.width('100%').height('100%').align(Alignment.Top).backgroundColor(getThemeColors().bg)
    }
    .onReady((ctx: NavDestinationContext) => { this.pathStack = ctx.pathStack; })
    .onShown(() => { this.vm.refresh(); })
    .hideTitleBar(true)
  }
}
