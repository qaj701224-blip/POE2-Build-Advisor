# 从这里开始

请先读 [README 的首次使用步骤](README.md#第一次使用)。在能看到 `install.ps1` 的文件夹打开 PowerShell。

若已有一份 XML，直接运行 `.\poe2-build-advisor\scripts\char-report.ps1 -Build '你的 XML 完整路径' -XmlOnly -Details` 即可。需要自动刷新时，再安装本机扩展。

## 用 PoeStash 查资产

在项目根目录运行下面的命令，单独安装 [查资产技能](poe2-wealth/SKILL.md)。保留项目目录，在 Codex 新会话说「查一下流放之路 2 现在有多少 D」。无需绑定 XML。首次使用请在 Chrome 登录 PoeStash 并按网站提示安装 PoeStash Sync。公开仓库页会让其他玩家在市集看到物品。

```powershell
$root = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }
$skills = Join-Path $root 'skills'
[void][IO.Directory]::CreateDirectory($skills)
New-Item -ItemType Junction -Path (Join-Path $skills 'poe2-wealth') -Target (Resolve-Path .\poe2-wealth).Path
```

[安装、备份与排查](使用说明-给人看.md) · [项目主页](https://github.com/qaj701224-blip/POE2-Build-Advisor)
