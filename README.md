# ArchivePilot

macOS 上的压缩包浏览器：**不解压就能看包里的东西**。给 7-Zip 在 Mac 上补上那个一直缺的图形界面。

## 跑起来

```bash
cd ArchivePilot
./build.sh                 # 只编译打包，产物在 build/ArchivePilot.app
./install.sh               # 编译 + 装到 /Applications + 注册 LaunchServices + 设为默认
```

第一次构建约 20 秒，之后增量 1 秒左右。

装完之后，7z / zip / rar / tar / gz 双击就是 ArchivePilot 打开（`xz`、`bz2` 这两个单文件压缩格式在 macOS 26 上会被系统挡下来，需要在 Finder 里右键 → 显示简介 → 打开方式 → 全部更改 手动指一次；app 菜单里的「ArchivePilot → 设为默认压缩软件」也会提示哪些没成功）。

依赖一件事：官方 `7zz` 命令行（`brew install sevenzip`）。App 内置了路径探测，按 `/opt/homebrew/bin/7zz` → `/usr/local/bin/7zz` → Keka 自带 `keka7zz` 的顺序找。

## 能干什么

- 打开 `7z / zip / rar / tar / gz / xz / bz2 / iso / dmg …`，直接列出内部目录树
- **选中任意文件看预览**，走系统 Quick Look：文本、图片、PDF、Office、音视频都能看，不需要解压整个包、不需要打开别的 App
- 双击文件用默认程序打开（内部先解到缓存）
- 选中某一项或整个包解压到指定目录，带密码提示
- 包内搜索，搜索态下每行带父目录路径，避免同名文件混淆
- 拖文件进窗口即打开；`.7z/.zip/.rar` 关联后可双击打开

## 快捷键

| 操作 | 快捷键 |
| --- | --- |
| 打开压缩包 | ⌘O |
| 解压所选 | ⇧⌘E |
| 全部解压 | ⌥⌘E |

## 命令行参数（调试 / 脚本用）

```bash
open build/ArchivePilot.app --args <archive> [options]

--select <包内路径>     打开后自动选中并预览，例如 --select docs/notes.txt
--search <关键词>       打开后直接进入过滤态
--extract-to <目录>     无面板直接全部解压，适合脚本
```

## 架构

四层，互不耦合，改一层不用碰别的：

| 层 | 文件 | 职责 |
| --- | --- | --- |
| 后端 | `Services/SevenZip.swift` | 唯一跟 7zz 打交道的地方：`l -slt` 列举、`e -so` 单条流式解出、`x` 批量解压；解析 `-slt` 文本成结构体 |
| 状态 | `Services/ArchiveStore.swift` | 打开/刷新/选中/预览/解压的状态机，管理会话缓存目录、密码重试、搜索过滤 |
| 树 | `Views/FileTreeView.swift` | `NSOutlineView` 包装（SwiftUI 的 List 撑不住大目录拖拽和原生选中行为），自绘行单元 |
| 预览 | `Views/PreviewPane.swift` | `QLPreviewView` 包装，把缓存文件交给系统渲染 |

设计上的两个关键取舍：

1. **不自研 7z 解析器**。固实块、加密头、BCJ2/ARM64 过滤器这些东西自己实现是无底洞，直接用 `7zz` 当子进程，格式覆盖率和官方完全一致。代价是每次预览要起进程，用缓存抹平。
2. **不自绘预览器**。文本、图片、PDF、视频各写一套渲染逻辑毫无意义，Quick Look 一个视图全包了，且和 Finder 观感一致。

## 已知限制

- 固实（solid）包取单个文件需要从块头解码，大包首次预览会等一会儿；已按条目缓存，重复看不再解
- 只读，不支持往包里增删改（要改必须整包重写，属于 0.2 之后的事）
- 加密包若开启了文件名加密（`-mhe=on`），列举阶段就要密码，弹窗只问一次，错密码不会无限重试
- 预览上限 2 GB，超过提示直接解压

## 下一步可做

- [ ] 列视图加「压缩后大小 / 压缩率」列，做成真正的多列表格
- [ ] 多选 + 批量解压
- [ ] 双栏模式（左边包内、右边本地目录，像 Windows 版 7-Zip FM）
- [ ] Finder 右键菜单扩展（需另写 Finder Sync Extension）
- [ ] 记住窗口大小 / 上次打开的目录

## 许可

MIT，见 [LICENSE](LICENSE)。
