# 鼠标助手 macOS

**[下载 Mac 中文版 0.9.8 安装包](https://github.com/zy2589/shubiaozhushou/releases/download/v0.9.8/MouseHelper-0.9.8-macOS-arm64.dmg)**

[Releases 下载页面](https://github.com/zy2589/shubiaozhushou/releases/latest)

原生 Swift、SwiftUI 和 AppKit 鼠标手势工具，中文界面。当前版本 0.9.8。

支持全局右键自由绘制、三次样本训练、原生菜单优先执行、自定义快捷键、应用启动、窗口操作、截图与剪贴板、多窗口实时镜像置顶，以及访达智能删除。初始不预设手势。

## 0.9.8 更新（2026-12-14）

- 新增截图标注工具栏，包括箭头、直线、矩形、圆形、画笔、文字、马赛克、颜色、粗细与撤销。
- 滚轮以鼠标所在位置为中心缩放，保留原始像素；复制和保存按原始分辨率合成标注。
- 工具栏始终位于截图上方，顶部空间不足时截图下移让出空间。
- 点击“完成”后工具栏隐藏，鼠标移入也不会重新弹出。
- 编辑状态下右键取消绘制，完成后右键关闭、双击缩小或恢复。

## 安装

在 Releases 下载 DMG 安装包。打开 DMG，将应用拖到“应用程序”。当前安装包为 Apple 芯片版本，构建环境为 macOS 27.2 SDK，最低系统版本为 macOS 27.2。

本地构建使用临时签名，尚未 Apple 公证。更新后可能需要在系统设置中重新添加“鼠标助手”的设备控制和录屏权限。访达整理另需自动化权限。

## 构建

需要 Mac 和 Xcode Command Line Tools。

```bash
bash build.sh
bash package.sh
```

生成“鼠标助手.app”和 DMG。脚本不下载安装依赖。默认使用当前 Mac 架构。Intel 构建未验证。

## 重要行为与限制

- 置顶为单窗口实时捕获镜像，点击后切回原窗口操作，并非改变第三方原窗口层级。
- 右键单击对应镜像或原窗口取消该窗口置顶。
- 截图会替换系统剪贴板。
- 实体 Delete 仅在访达文件列表中映射为移到废纸篓，其他应用保留原按键。
- 智能删除手势在浏览器中发送退格键，支持网页自行处理选区。
- “关闭窗口”当前调用原窗口关闭按钮，退出应用是独立动作。按场景统一关闭的完整策略尚未实现。
- 无法保证所有应用的自定义控件均暴露可用菜单，映射键提供兼容路径。
- 自动测试不等于实际用户手绘准确率。源代码中的部分屏幕捕获 API 在当前 SDK 有弃用警告。

## 文件

Main.swift 提供界面。Engine.swift 处理事件及动作。Recognition.swift 与 Stroke.swift 处理识别。NativeMenu.swift 与 MappedKeys.swift 执行菜单和按键。LivePin.swift 实现镜像置顶。Shot.swift 处理截图，ScreenshotEditor.swift 提供标注和缩放。SmartDelete.swift 处理访达删除。

## 参考

开发过程中参考了 StrokesPlus、MacGesture、StrokeMouse、Topit 和 $1 识别器的公开资料。参见“手势识别对比.md”和“原生命令核查.md”。未将这些项目的完整实现或二进制包含在此目录中。此仓库不包含个人手势配置、凭据或系统授权数据。

## 验证

Tests/Screenshot/main.swift 验证原始像素尺寸、标注合成、五档显示缩放下 PNG 输出一致、马赛克输出与撤销。Tests/DeleteRouting/main.swift 检查浏览器删除映射事件。自动检查不能替代真实应用交互验证。
