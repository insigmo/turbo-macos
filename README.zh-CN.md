[English](README.md) | [Русский](README.ru.md) | **简体中文** | [Español](README.es.md) | [Français](README.fr.md) | [العربية](README.ar.md) | [Italiano](README.it.md) | [Deutsch](README.de.md)

# turbo-macos

两个脚本，让没有 GPU 加速的 macOS 虚拟机（VMware + OpenCore，例如 [OC4VM](https://github.com/DrDonk/OC4VM)）或 OpenCore 黑苹果尽可能快、尽可能轻。为了速度，牺牲外观。

- **`mac-turbo.sh`** 在 macOS 内运行。它先备份，再通过 OpenCore 关闭 SIP 并重启；你登录后它会优化系统，把自己从开机启动中移除，然后再重启一次。
- **`vm-turbo.ps1`** 在 Windows 宿主机上运行。它根据宿主机实际的 CPU 和内存，调整虚拟机的 `.vmx` 文件和宿主机本身。

## 为什么

VMware 中的 macOS 得不到 Metal 加速，所以 WindowServer 只能用 CPU 进行软件渲染。Liquid Glass、透明、模糊和动画都变得很昂贵；macOS 自己启动的几十个后台服务也一样：Siri、Apple Intelligence、照片和媒体分析、iCloud、遥测、Spotlight 索引。

在一台虚拟机上的实测（VMware Workstation 中的 macOS 26.7.2，4 个 vCPU，8 GB 内存，宿主机为 Ryzen 7 5700U）：

| | 之前 | 之后 |
|---|---|---|
| 开机几分钟后的 load average | 348 | 0.4 |
| 运行中的进程 | 约 500 | 约 300 |
| 空闲内存 | 355 MB | 4.2 GB |

## 警告

- **SIP 会被关闭。** 没有系统完整性保护（SIP），获得 root 权限的恶意软件可以修改系统文件，并且更容易隐藏。macOS 更新会以完整安装包（约 15 GB）而不是小的增量包下发，部分应用（Apple Pay、部分 iOS 应用）可能拒绝运行。
- **`vm-turbo.ps1` 会给 Windows Defender 添加排除项**：虚拟机文件夹和 `vmware-vmx.exe`。Defender 将不再扫描那里的文件。
- **很多功能会失效**（见[哪些功能会失效](#哪些功能会失效)）。
- 错误地修改 OpenCore 的 `config.plist` 可能导致虚拟机无法启动。**请先给虚拟机做快照。**
- 两个脚本都会备份它们修改的内容并能还原，但这是不受支持的配置，风险自负。

## 快速开始

1. 在 VMware 中给虚拟机做快照。
2. 关闭 macOS。在 Windows 宿主机上**以管理员身份**打开 PowerShell：
   ```powershell
   Invoke-WebRequest https://raw.githubusercontent.com/insigmo/turbo-macos/master/vm-turbo.ps1 -OutFile vm-turbo.ps1
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1 -DryRun
   powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1
   ```
3. 启动虚拟机。在 macOS 中打开“终端”：
   ```bash
   curl -fsSL https://raw.githubusercontent.com/insigmo/turbo-macos/master/mac-turbo.sh -o mac-turbo.sh
   sudo bash mac-turbo.sh
   ```
4. Mac 会重启。再次登录后请等待：会有通知提示正在优化，完成后 Mac 会再重启一次。

## mac-turbo.sh

```bash
sudo bash mac-turbo.sh            # 开始：备份、关闭 SIP、重启、优化、重启
bash mac-turbo.sh status          # 显示脚本看到的状态；不做任何修改
sudo bash mac-turbo.sh restore    # 从备份还原一切（包括 SIP）并重启
```

### 运行流程

1. **备份**到 `~/speedup-backup`：用户偏好设置、已禁用服务列表、电源设置、Spotlight 状态、壁纸存储、软件更新和崩溃报告的偏好设置、OpenCore `config.plist` 的副本，以及 `csr-active-config` 的原始值。已有的备份永远不会被覆盖，所以第一次备份始终保存原始状态。
2. **关闭 SIP。** 脚本找到 `EFI/OC/config.plist`（必要时挂载 EFI 分区），把 `csr-active-config` 设为 `FF0F0000`，并把该键加入 `NVRAM > Delete`，让 OpenCore 在启动时写入它。然后安装一个 LaunchDaemon 并重启。
3. **重启之后**，守护进程会等你登录（因为一半设置存在于用户会话中），然后开始优化。
4. **清理。** 删除 LaunchDaemon，最后再重启一次。

如果 SIP 已经关闭，脚本会立即优化并只重启一次。如果找不到 OpenCore 配置（真正的 Mac），脚本会停止，并提示你在恢复模式中运行 `csrutil disable`。

运行日志：`/var/log/mac-turbo.log`。

### 修改内容

| 方面 | 修改 |
|---|---|
| 视觉 | 开启“减少透明度”和“减少动态效果”，关闭 Liquid Glass（`com.apple.SwiftUI.DisableSolarium`），关闭窗口、滚动、快速查看、程序坞和访达的动画 |
| 桌面 | 静态黑色壁纸，空闲画面也一样（不再播放航拍视频），桌面不显示图标，关闭台前调度和小组件 |
| 用户服务 | 禁用并卸载 125 个 launch agent：Siri、Apple Intelligence、照片和媒体分析、iCloud、查找、信息和 FaceTime、Game Center、屏幕使用时间、HomeKit、建议、分析、Spotlight 界面 |
| 系统服务 | 24 个守护进程：崩溃报告、分析、spindump、tailspin、电源日志、查找、Game Controller、模型管理、神经网络引擎和触控 ID 服务 |
| Spotlight | 所有宗卷关闭索引，并清除索引 |
| 电源 | 不睡眠、不待机、无 Power Nap、无网络唤醒，删除睡眠镜像 |
| 更新 | 安全更新照常安装，大型 macOS 更新不再在后台预先下载 |

一个登录代理（`~/Library/LaunchAgents/local.speedup.disable-agents.plist`）会在每次登录时重新应用用户服务列表。

刻意保留不动：屏幕录制、TCC、剪贴板、音频、辅助功能和网络（让远程桌面工具继续可用）、Safari、软件更新、键盘输入法菜单、FileVault。

### 哪些功能会失效

Siri 和 Apple Intelligence、iCloud 和“查找”、“信息”和 FaceTime、隔空投送和接力、日历和提醒事项同步、定位请求、文字转语音、Spotlight 搜索和 Cmd+空格（请从访达或程序坞打开应用）、动态壁纸和航拍壁纸。

### 还原

`sudo bash mac-turbo.sh restore` 会导入保存的偏好设置，重新启用之前处于启用状态的所有服务，重新开启 Spotlight 索引，把电源设置恢复为 macOS 默认值，还原壁纸和更新设置，把原始的 `csr-active-config` 写回 OpenCore 和 NVRAM，删除开机启动项和登录代理，然后重启。

## vm-turbo.ps1

在 Windows 宿主机上以管理员身份运行 PowerShell，并确保虚拟机已关机。

```powershell
.\vm-turbo.ps1 -DryRun            # 显示计划；不做修改，不需要管理员权限
.\vm-turbo.ps1                    # 应用（会先备份）
.\vm-turbo.ps1 -NoNvme            # 应用，但系统盘保留在 SATA 上
.\vm-turbo.ps1 -RemoveStaleVmem   # 同时删除虚拟机文件夹中残留的 *.vmem 内存文件
.\vm-turbo.ps1 -Restore           # 还原 .vmx、VMware 的 config.ini、Defender 和电源计划
.\vm-turbo.ps1 -VmxPath C:\VMs\macos\macos.vmx   # 显式指定虚拟机
```

不指定 `-VmxPath` 时，脚本会从 VMware Workstation 的最近虚拟机列表中选取第一个客户机操作系统为 `darwin` 的虚拟机。

| 位置 | 修改 |
|---|---|
| CPU | vCPU 数 = 物理核心数 − 2（2 到 8 个），全部放在一个插槽中 |
| 内存 | 绝不减少；如果宿主机内存的一半更大，则增加到该值，但不超过宿主机内存 − 4 GB，也不超过 16 GB |
| 内存文件 | `mainMem.useNamedFile = FALSE`：虚拟机内存不再镜像到磁盘上的 `.vmem` 文件 |
| 内存开销 | `MemTrimRate = 0`，`sched.mem.pshare.enable = FALSE` |
| 磁盘 | 系统盘从 SATA 改为 NVMe（用 `-NoNvme` 跳过） |
| Defender | 虚拟机文件夹和 `vmware-vmx.exe` 不再被扫描 |
| 电源 | “高性能”电源计划 |
| VMware | `config.ini` 中设置 `prefvmx.minVmMemPct = 100`：虚拟机内存保留在宿主机物理内存中 |

不修改：网卡（OC4VM 有意使用 `e1000e`）、声音、3D 设置。强制开启 3D 加速并不能让 macOS 获得 Metal，还可能导致 VMware 崩溃。

备份保存在 `.vmx` 旁边的 `vm-turbo-backup\` 中。如果迁移磁盘后 macOS 无法启动，请运行 `.\vm-turbo.ps1 -Restore`。

`prefvmx.minVmMemPct = 100` 会让虚拟机的全部内存保留在物理内存中，因此在内存较小的宿主机上，VMware 可能拒绝同时启动第二台虚拟机。

## 已知限制

- **屏幕录制可能导致 WindowServer 崩溃。** 在软件渲染下，如果某个应用向 ScreenCaptureKit 请求 10 位或 YUV 输出，WindowServer 会崩溃（`The software renderer does not support 10-bit or YUV DisplayStream output`）。随后 macOS 重启会话，桌面会闪白。修复应在进行录制的应用中完成：改为请求 8 位 BGRA（`kCVPixelFormatType_32BGRA`）。
- 航拍壁纸扩展仍会被 WallpaperAgent 加载（约 14 MB）。要移除它需要修改已签名封存的系统宗卷。
- 只有在 SIP 关闭时，被禁用的服务在重启后才会保持禁用。
- 服务列表是针对 x86_64 上的 macOS 26 Tahoe 调整的。在其他版本中，部分标签可能不存在，会被跳过。

## 测试环境

macOS 26.7.2（Tahoe），Windows 11 上的 VMware Workstation，OC4VM 3.0.1，宿主机 AMD Ryzen 7 5700U，16 GB 内存。

## 许可证

[GPL-3.0](LICENSE)
