# 拖图生成图标文件夹 App

一个轻量 Windows 桌面小工具：把图片拖进窗口，自动创建一个以该图片为图标的新文件夹。

![平台](https://img.shields.io/badge/platform-Windows-blue)
![PowerShell](https://img.shields.io/badge/PowerShell-5%2B-5391FE)

## 功能

- 支持拖拽图片生成图标文件夹
- 支持一次选择或拖入多张图片
- 支持自定义创建位置和文件夹名
- 自动生成多尺寸 `.ico` 文件
- 自动写入 `desktop.ini` 并刷新资源管理器图标缓存

## 支持格式

- PNG
- JPG
- JPEG
- BMP

## 使用方法

下载项目后，双击：

```text
打开App.cmd
```

然后把图片拖入窗口中的黄色区域即可。默认会在桌面创建新文件夹。

## 文件说明

```text
.
├── DropImageFolderApp.ps1  # 主程序
├── 打开App.cmd             # 双击启动入口
├── 使用说明.md             # 中文使用说明
└── README.md               # 项目说明
```

## 自测命令

可以用下面的命令指定一张图片做快速测试：

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\DropImageFolderApp.ps1 -SelfTest -SelfTestImage "C:\path\to\image.png" -OutputRoot "$env:TEMP"
```

## 系统要求

- Windows
- Windows PowerShell 5 或更高版本
- .NET Framework 自带的 Windows Forms / System.Drawing 支持

## 许可证

暂未指定许可证。
