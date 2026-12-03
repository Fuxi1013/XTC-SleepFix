# XTC SleepFix

> 解决 **小天才 Z11（ND08 / Android 11）** 息屏 3 分钟后清空后台的问题。

作者：**芙席**

## 这是什么

Z11 的 `system_server` 里有一条 BBK/XTC 定制的“长睡眠清理”逻辑：
息屏满 3 分钟时，遍历所有**第三方应用**进程，若判定“没在放音、也没发广播”，
就以 `long sleep kill third party app` 为理由把整个包（含所有子进程）杀掉。
即使应用做了保活、前台服务、`adj 100` 甚至正在播放音频，也可能被清掉。

本模块是一个 **LSPosed 模块**，在 `system_server`（包名 `android`）里把
`ActivityManagerService.isLongSleep()` 固定返回 `false`，从根上关掉这条清理逻辑：

```
01:23:55.507  PowerManagerService: bbk_third_party_app sleep 3 minute   ← 触发点照常出现
              long sleep kill third party app 出现次数：0
```

同时附带兜底 hook：按 reason 拦截 `ProcessRecord.kill`（2 个重载）与
`ProcessList.removeProcessLocked`（2 个重载），即使厂商改了方法名也能兜底。

## 适用环境

| 项 | 要求 |
|---|---|
| 设备 | 小天才 Z11（ND08 / monaco_go），Android 11 / SDK 30 |
| Root | Magisk |
| 框架 | LSPosed（Riru 或 Zygisk 版均可） |
| 作用域 | `system`（system_server） |

## 安装

```bash
adb install -r dist/XTCSleepFix.apk
adb shell su -c "/data/adb/modules/riru_lsposed/lspd-cli activate com.fuxi.xtcsleepfix --scope system --replace"
adb reboot
```

> Zygisk 版 LSPosed 如果没有 `lspd-cli`，也可以在 LSPosed 管理器里
> 勾选模块 → 作用域选“系统” → 重启。

## 验证

```bash
adb shell su -c "logcat -d | grep XTC-SleepFix"
```

开机后应看到：

```
[XTC-SleepFix] isLongSleep() hooked -> false
[XTC-SleepFix] kill-by-reason hooks installed: 4/4
```

息屏 4 分钟后，`logcat` 里不应再出现 `long sleep kill third party app`。

## 卸载

```bash
adb shell su -c "/data/adb/modules/riru_lsposed/lspd-cli disable com.fuxi.xtcsleepfix"
adb uninstall com.fuxi.xtcsleepfix
adb reboot
```

## 构建

仓库自带两套等价脚本，都只依赖 **JDK 11+** 与 **Android SDK Build-Tools**，
不依赖 Gradle（Xposed API 由 `stubs/` 提供，编译期使用、不打包进 APK）。

### Windows

```powershell
# 可选：设置 JDK / SDK 路径；不设置时脚本会自动查找
$env:JAVA_HOME = "D:\Program Files\Android\Android Studio\jbr"
$env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk"
.\build.ps1
```

### Linux / macOS

```bash
export ANDROID_HOME="$HOME/Android/Sdk"
bash build.sh
```

产物：`build_out/XTCSleepFix.apk`（同时复制到 `dist/`）。

### GitHub Actions

推送 tag（如 `v1.1`）会自动构建并创建 Release：

```bash
git tag v1.1
git push origin v1.1
```

## 目录结构

```
XTC-SleepFix/
├─ app/src/main/
│  ├─ AndroidManifest.xml        # xposedmodule 元数据、介绍文案
│  ├─ assets/xposed_init         # 入口类
│  └─ java/com/xtc/sleepfix/     # hook 源码
├─ stubs/                        # Xposed API 编译桩（不打包）
├─ build.ps1 / build.sh          # 构建脚本
├─ dist/                         # 预编译 APK
└─ .github/workflows/build.yml   # CI
```

## 风险与说明

- hook 运行在 `system_server`，本模块只做“返回常量 / 按 reason 拦截”，
  所有 hook 均用 `try/catch` 包裹，单条失败不会导致 system_server 崩溃。
- `isLongSleep()=false` 会同时关闭息屏广播拦截与三方服务重启限制，
  **后台更活跃、待机耗电会上升**，属预期行为。
- 若固件更新改了方法名/签名，hook 会失效（`logcat` 中不再出现
  `[XTC-SleepFix]`），需要按新方法签名调整源码。

## 免责声明

本项目仅供个人设备的学习、研究与自用，不鼓励、不参与任何商业用途或
侵犯他人设备/服务的行为。刷机、Root、使用 Xposed 模块均有风险，
因使用本模块导致的设备异常、数据丢失等后果由使用者自行承担。

## License

[MIT](LICENSE) © 2026 芙席
