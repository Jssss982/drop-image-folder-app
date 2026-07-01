param(
    [switch] $SelfTest,
    [string] $SelfTestImage,
    [string] $OutputRoot
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

try {
    Add-Type @"
using System;
using System.Runtime.InteropServices;

public static class FolderIconShellNotify {
    [DllImport("shell32.dll")]
    public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
}
"@
}
catch {
    # The type may already exist if the script is reloaded in the same session.
}

function Get-DefaultOutputRoot {
    return [Environment]::GetFolderPath("Desktop")
}

function Get-SafeFileName {
    param([string] $Name)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        $Name = "图片图标文件夹"
    }

    foreach ($char in [System.IO.Path]::GetInvalidFileNameChars()) {
        $Name = $Name.Replace($char, "_")
    }

    $Name = ($Name -replace "\s+", " ").Trim()

    if ([string]::IsNullOrWhiteSpace($Name)) {
        $Name = "图片图标文件夹"
    }

    if ($Name.Length -gt 48) {
        $Name = $Name.Substring(0, 48).Trim()
    }

    return $Name
}

function Get-UniqueFolderPath {
    param(
        [string] $Root,
        [string] $BaseName
    )

    $safeName = Get-SafeFileName -Name $BaseName
    $candidate = Join-Path $Root $safeName

    if (-not (Test-Path -LiteralPath $candidate)) {
        return $candidate
    }

    for ($i = 2; $i -lt 1000; $i++) {
        $candidate = Join-Path $Root "$safeName ($i)"
        if (-not (Test-Path -LiteralPath $candidate)) {
            return $candidate
        }
    }

    throw "找不到可用的文件夹名称，请换一个名字。"
}

function Assert-SupportedImage {
    param([string] $ImagePath)

    if (-not (Test-Path -LiteralPath $ImagePath)) {
        throw "图片不存在：$ImagePath"
    }

    $extension = [System.IO.Path]::GetExtension($ImagePath).ToLowerInvariant()
    $supported = @(".png", ".jpg", ".jpeg", ".bmp")

    if ($supported -notcontains $extension) {
        throw "暂时只支持 PNG / JPG / JPEG / BMP 图片。"
    }
}

function New-IconFromImage {
    param(
        [string] $SourceImage,
        [string] $OutputIcon
    )

    $sizes = @(256, 128, 64, 48, 32, 16)
    $pngItems = New-Object "System.Collections.Generic.List[byte[]]"
    $source = [System.Drawing.Image]::FromFile($SourceImage)

    try {
        foreach ($size in $sizes) {
            $bitmap = New-Object System.Drawing.Bitmap $size, $size
            $graphics = [System.Drawing.Graphics]::FromImage($bitmap)

            try {
                $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
                $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                $graphics.Clear([System.Drawing.Color]::Transparent)

                $scale = [Math]::Min($size / $source.Width, $size / $source.Height)
                $drawWidth = [int]($source.Width * $scale)
                $drawHeight = [int]($source.Height * $scale)
                $drawX = [int](($size - $drawWidth) / 2)
                $drawY = [int](($size - $drawHeight) / 2)

                $graphics.DrawImage($source, $drawX, $drawY, $drawWidth, $drawHeight)

                $stream = New-Object System.IO.MemoryStream
                try {
                    $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
                    $pngItems.Add($stream.ToArray())
                }
                finally {
                    $stream.Dispose()
                }
            }
            finally {
                $graphics.Dispose()
                $bitmap.Dispose()
            }
        }
    }
    finally {
        $source.Dispose()
    }

    $fileStream = [System.IO.File]::Open($OutputIcon, [System.IO.FileMode]::Create)
    $writer = New-Object System.IO.BinaryWriter($fileStream)

    try {
        $writer.Write([UInt16]0)
        $writer.Write([UInt16]1)
        $writer.Write([UInt16]$sizes.Count)

        $offset = 6 + (16 * $sizes.Count)

        for ($i = 0; $i -lt $sizes.Count; $i++) {
            $size = $sizes[$i]
            $bytes = $pngItems[$i]
            $dimension = if ($size -eq 256) { [byte]0 } else { [byte]$size }

            $writer.Write($dimension)
            $writer.Write($dimension)
            $writer.Write([byte]0)
            $writer.Write([byte]0)
            $writer.Write([UInt16]1)
            $writer.Write([UInt16]32)
            $writer.Write([UInt32]$bytes.Length)
            $writer.Write([UInt32]$offset)

            $offset += $bytes.Length
        }

        foreach ($bytes in $pngItems) {
            $writer.Write($bytes)
        }
    }
    finally {
        $writer.Dispose()
        $fileStream.Dispose()
    }
}

function Update-ExplorerIconCache {
    try {
        if (Get-Command ie4uinit.exe -ErrorAction SilentlyContinue) {
            & ie4uinit.exe -show | Out-Null
        }
    }
    catch {
        # Best effort only.
    }

    try {
        [FolderIconShellNotify]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    catch {
        # Best effort only.
    }
}

function New-FolderWithImageIcon {
    param(
        [string] $ImagePath,
        [string] $Root,
        [string] $PreferredName
    )

    Assert-SupportedImage -ImagePath $ImagePath

    if (-not (Test-Path -LiteralPath $Root)) {
        New-Item -ItemType Directory -Path $Root -Force | Out-Null
    }

    $imageItem = Get-Item -LiteralPath $ImagePath
    $folderName = if ([string]::IsNullOrWhiteSpace($PreferredName)) {
        [System.IO.Path]::GetFileNameWithoutExtension($imageItem.Name)
    }
    else {
        $PreferredName
    }

    $targetFolder = Get-UniqueFolderPath -Root $Root -BaseName $folderName
    New-Item -ItemType Directory -Path $targetFolder -Force | Out-Null

    $sourceExtension = $imageItem.Extension.ToLowerInvariant()
    $copiedImage = Join-Path $targetFolder "icon$sourceExtension"
    Copy-Item -LiteralPath $imageItem.FullName -Destination $copiedImage -Force

    $iconName = "folder_icon.ico"
    $iconPath = Join-Path $targetFolder $iconName
    $iniPath = Join-Path $targetFolder "desktop.ini"

    New-IconFromImage -SourceImage $copiedImage -OutputIcon $iconPath

    $iniText = @"
[.ShellClassInfo]
IconResource=$iconName,0
IconFile=$iconName
IconIndex=0
[ViewState]
Mode=
Vid=
FolderType=Generic
"@

    Set-Content -LiteralPath $iniPath -Value $iniText -Encoding ASCII

    $folderItem = Get-Item -LiteralPath $targetFolder -Force
    $folderItem.Attributes = $folderItem.Attributes -bor [System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::System

    $iniItem = Get-Item -LiteralPath $iniPath -Force
    $iniItem.Attributes = $iniItem.Attributes -bor [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System

    $iconItem = Get-Item -LiteralPath $iconPath -Force
    $iconItem.Attributes = $iconItem.Attributes -bor [System.IO.FileAttributes]::Hidden

    (Get-Item -LiteralPath $targetFolder -Force).LastWriteTime = Get-Date
    Update-ExplorerIconCache

    return $targetFolder
}

if ($SelfTest) {
    if ([string]::IsNullOrWhiteSpace($SelfTestImage)) {
        throw "SelfTestImage is required in self-test mode."
    }

    $root = if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
        Get-DefaultOutputRoot
    }
    else {
        $OutputRoot
    }

    $created = New-FolderWithImageIcon -ImagePath $SelfTestImage -Root $root -PreferredName "App自测图标文件夹"
    Write-Output $created
    exit 0
}

[System.Windows.Forms.Application]::EnableVisualStyles()

$defaultRoot = if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    Get-DefaultOutputRoot
}
else {
    $OutputRoot
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "拖图生成图标文件夹"
$form.StartPosition = "CenterScreen"
$form.Size = New-Object System.Drawing.Size(620, 430)
$form.MinimumSize = New-Object System.Drawing.Size(560, 390)
$form.BackColor = [System.Drawing.Color]::FromArgb(250, 247, 239)
$form.AllowDrop = $true

$titleLabel = New-Object System.Windows.Forms.Label
$titleLabel.Text = "把图片拖进来，自动创建一个同款图标文件夹"
$titleLabel.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 15, [System.Drawing.FontStyle]::Bold)
$titleLabel.ForeColor = [System.Drawing.Color]::FromArgb(76, 56, 39)
$titleLabel.AutoSize = $true
$titleLabel.Location = New-Object System.Drawing.Point(28, 24)
$form.Controls.Add($titleLabel)

$subtitleLabel = New-Object System.Windows.Forms.Label
$subtitleLabel.Text = "支持 PNG / JPG / JPEG / BMP。默认创建到桌面。"
$subtitleLabel.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
$subtitleLabel.ForeColor = [System.Drawing.Color]::FromArgb(120, 99, 80)
$subtitleLabel.AutoSize = $true
$subtitleLabel.Location = New-Object System.Drawing.Point(31, 58)
$form.Controls.Add($subtitleLabel)

$dropPanel = New-Object System.Windows.Forms.Panel
$dropPanel.AllowDrop = $true
$dropPanel.BackColor = [System.Drawing.Color]::FromArgb(255, 238, 173)
$dropPanel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$dropPanel.Location = New-Object System.Drawing.Point(32, 91)
$dropPanel.Size = New-Object System.Drawing.Size(540, 145)
$form.Controls.Add($dropPanel)

$dropLabel = New-Object System.Windows.Forms.Label
$dropLabel.AllowDrop = $true
$dropLabel.Text = "拖一张图片到这里"
$dropLabel.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 20, [System.Drawing.FontStyle]::Bold)
$dropLabel.ForeColor = [System.Drawing.Color]::FromArgb(88, 57, 32)
$dropLabel.AutoSize = $false
$dropLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$dropLabel.Dock = [System.Windows.Forms.DockStyle]::Fill
$dropPanel.Controls.Add($dropLabel)

$rootLabel = New-Object System.Windows.Forms.Label
$rootLabel.Text = "创建位置"
$rootLabel.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
$rootLabel.AutoSize = $true
$rootLabel.Location = New-Object System.Drawing.Point(32, 257)
$form.Controls.Add($rootLabel)

$rootBox = New-Object System.Windows.Forms.TextBox
$rootBox.Text = $defaultRoot
$rootBox.Location = New-Object System.Drawing.Point(104, 253)
$rootBox.Size = New-Object System.Drawing.Size(360, 25)
$form.Controls.Add($rootBox)

$chooseRootButton = New-Object System.Windows.Forms.Button
$chooseRootButton.Text = "选择"
$chooseRootButton.Location = New-Object System.Drawing.Point(476, 251)
$chooseRootButton.Size = New-Object System.Drawing.Size(96, 29)
$form.Controls.Add($chooseRootButton)

$nameLabel = New-Object System.Windows.Forms.Label
$nameLabel.Text = "文件夹名"
$nameLabel.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
$nameLabel.AutoSize = $true
$nameLabel.Location = New-Object System.Drawing.Point(32, 299)
$form.Controls.Add($nameLabel)

$nameBox = New-Object System.Windows.Forms.TextBox
$nameBox.Location = New-Object System.Drawing.Point(104, 295)
$nameBox.Size = New-Object System.Drawing.Size(360, 25)
$form.Controls.Add($nameBox)

$pickImageButton = New-Object System.Windows.Forms.Button
$pickImageButton.Text = "选择图片"
$pickImageButton.Location = New-Object System.Drawing.Point(476, 293)
$pickImageButton.Size = New-Object System.Drawing.Size(96, 29)
$form.Controls.Add($pickImageButton)

$openAfterCheck = New-Object System.Windows.Forms.CheckBox
$openAfterCheck.Text = "创建后在资源管理器里选中新文件夹"
$openAfterCheck.Checked = $true
$openAfterCheck.AutoSize = $true
$openAfterCheck.Location = New-Object System.Drawing.Point(104, 333)
$form.Controls.Add($openAfterCheck)

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Text = "准备好了。"
$statusLabel.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
$statusLabel.ForeColor = [System.Drawing.Color]::FromArgb(80, 111, 76)
$statusLabel.AutoSize = $false
$statusLabel.Location = New-Object System.Drawing.Point(32, 365)
$statusLabel.Size = New-Object System.Drawing.Size(540, 24)
$form.Controls.Add($statusLabel)

$createFromFiles = {
    param([string[]] $Files)

    $imageFiles = @($Files | Where-Object {
        $ext = [System.IO.Path]::GetExtension($_).ToLowerInvariant()
        @(".png", ".jpg", ".jpeg", ".bmp") -contains $ext
    })

    if ($imageFiles.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("没有找到可用图片。请拖入 PNG / JPG / JPEG / BMP。", "提示", "OK", "Information") | Out-Null
        return
    }

    $root = $rootBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($root)) {
        $root = Get-DefaultOutputRoot
        $rootBox.Text = $root
    }

    $preferredName = $null
    if ($imageFiles.Count -eq 1 -and -not [string]::IsNullOrWhiteSpace($nameBox.Text)) {
        $preferredName = $nameBox.Text.Trim()
    }

    try {
        $createdFolders = New-Object "System.Collections.Generic.List[string]"

        foreach ($image in $imageFiles) {
            $created = New-FolderWithImageIcon -ImagePath $image -Root $root -PreferredName $preferredName
            $createdFolders.Add($created)
        }

        $statusLabel.Text = "完成：已创建 $($createdFolders.Count) 个图标文件夹。"

        if ($openAfterCheck.Checked -and $createdFolders.Count -gt 0) {
            $last = $createdFolders[$createdFolders.Count - 1]
            Start-Process explorer.exe -ArgumentList "/select,`"$last`""
        }
    }
    catch {
        $statusLabel.Text = "失败：$($_.Exception.Message)"
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "创建失败", "OK", "Error") | Out-Null
    }
}

$dragEnter = {
    if ($_.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
        $_.Effect = [System.Windows.Forms.DragDropEffects]::Copy
        $dropPanel.BackColor = [System.Drawing.Color]::FromArgb(255, 226, 112)
    }
    else {
        $_.Effect = [System.Windows.Forms.DragDropEffects]::None
    }
}

$dragLeave = {
    $dropPanel.BackColor = [System.Drawing.Color]::FromArgb(255, 238, 173)
}

$dragDrop = {
    $dropPanel.BackColor = [System.Drawing.Color]::FromArgb(255, 238, 173)
    $files = [string[]]$_.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop)
    & $createFromFiles $files
}

$form.add_DragEnter($dragEnter)
$form.add_DragLeave($dragLeave)
$form.add_DragDrop($dragDrop)
$dropPanel.add_DragEnter($dragEnter)
$dropPanel.add_DragLeave($dragLeave)
$dropPanel.add_DragDrop($dragDrop)
$dropLabel.add_DragEnter($dragEnter)
$dropLabel.add_DragLeave($dragLeave)
$dropLabel.add_DragDrop($dragDrop)

$chooseRootButton.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = "选择新文件夹创建位置"
    $dialog.SelectedPath = $rootBox.Text

    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $rootBox.Text = $dialog.SelectedPath
    }
})

$pickImageButton.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = "图片文件|*.png;*.jpg;*.jpeg;*.bmp"
    $dialog.Multiselect = $true

    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        & $createFromFiles ([string[]]$dialog.FileNames)
    }
})

[void]$form.ShowDialog()
