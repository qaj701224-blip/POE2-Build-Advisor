#requires -Version 5.1
<#
.SYNOPSIS
  用首次手动导出的 PoE2 XML 建立本机配置，可选安装 Codex 技能和生成 Chrome 扩展。
.EXAMPLE
  .\install.ps1 -Character 'DemoHero' -Build "$HOME\Downloads\My Build.xml" -InstallSkill -WithChrome
.EXAMPLE
  .\install.ps1 -InstallSkill
#>
[CmdletBinding()]
param(
  [string]$Character = '',
  [string]$Build = '',
  [string]$OutputDir = '',
  [string]$League = '',
  [string[]]$ClassLabel = @(),
  [switch]$WithChrome,
  [switch]$InstallSkill
)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw '当前安装脚本支持 Windows PowerShell 5.1 和 Windows 上的 PowerShell 7。' }
$skill = Join-Path $PSScriptRoot 'poe2-build-advisor'
$config = Join-Path $skill 'config.json'
$bind = $Character -or $Build -or $OutputDir -or $WithChrome -or $League -or $ClassLabel.Count
if (!$bind -and !$InstallSkill) { throw '请使用 -Character 和 -Build 绑定 XML，或仅用 -InstallSkill 安装技能。' }
if ($bind -and (!$Character -or !$Build)) { throw '绑定需要完整的游戏角色名 -Character 和首次导出的 XML 路径 -Build。' }
if ($bind -and (Test-Path -LiteralPath $config)) { throw '已有 config.json，未覆盖。更新扩展请运行 node .\poe2-build-advisor\scripts\solved-exile\bridge.cjs install。切换角色请参阅使用说明。' }
if ($InstallSkill) {
  $codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }
  if ($codexHome -notmatch '^[A-Za-z]:[\\/]') { throw 'CODEX_HOME 应为本地绝对路径。' }
  $skills = Join-Path $codexHome 'skills'
  $link = Join-Path $skills 'poe2-build-advisor'
  $exists = Get-Item -Force -LiteralPath $link -ErrorAction SilentlyContinue
  if ($exists -and ($exists.LinkType -ne 'Junction' -or @($exists.Target) -notcontains $skill)) {
    throw "已有同名文件或技能，已保留。请检查 $link 或省略 -InstallSkill。"
  }
}
if ($bind) {
  if ($Character -ne $Character.Trim() -or $Character.Length -gt 90 -or $Character.EndsWith('.') -or
      $Character -match '^(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)' -or
      $Character.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) { throw '角色名不能包含路径、保留文件名或首尾空格。' }
  if ($ClassLabel.Count -gt 24) { throw '职业别名过多。' }
  foreach ($label in $ClassLabel) {
    if ([string]::IsNullOrWhiteSpace($label) -or $label.Length -gt 128) { throw '请填写网页上的职业或升华名称。' }
  }
  $src = Get-Item -LiteralPath $Build -ErrorAction Stop
  if ($src.PSIsContainer -or $src.Extension -ne '.xml' -or !$src.Length -or $src.Length -gt 16MB -or
      ($src.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '请选择本地完整 XML 文件，大小上限为 16 MB。' }
  . (Join-Path $skill 'scripts\poe2-lib.ps1')
  $digest = (Get-FileHash -LiteralPath $src.FullName -Algorithm SHA256).Hash
  $root = (Read-Poe2Xml ([IO.File]::ReadAllText($src.FullName))).PathOfBuilding2
  try { $summary = Test-Poe2ExportData $root $Character -RequireWeapon:$WithChrome }
  catch { throw "首次导出未通过检查（$($_.Exception.Message)）。请核对角色名、等级、装备、天赋和启用技能，扩展还要求有已装备的武器。" }
  if (!$OutputDir) { $OutputDir = Join-Path $documentsRoot "POE2-Build-Advisor\$Character" }
  if ($OutputDir -notmatch '^[A-Za-z]:[\\/]') { throw '-OutputDir 必须是本地绝对路径。' }
  $dest = [IO.Path]::GetFullPath($OutputDir).TrimEnd('\','/')
  if ($dest.Length -le 2 -or ($dest + '\').StartsWith($PSScriptRoot.TrimEnd('\') + '\',[StringComparison]::OrdinalIgnoreCase)) { throw '请把角色数据保存在仓库外的独立目录。' }
  $baseline = Join-Path $dest 'Baseline\original.xml'
  if (Test-Path -LiteralPath $baseline) { throw '该目录已有角色基线，未覆盖。请用 -OutputDir 指定新的独立目录。' }
  if ($WithChrome) {
    $node = (Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $major = & $node -p 'parseInt(process.versions.node,10)'
    if ($LASTEXITCODE -ne 0 -or [int]$major -lt 20) { throw 'Chrome 组件需要 Node.js 20 或更高版本。' }
    $chromeDir = Join-Path $dest 'Chrome'
    if ((Test-Path -LiteralPath $chromeDir) -and @(Get-ChildItem -LiteralPath $chromeDir -Force).Count) { throw '此输出目录已有扩展文件。请使用新的 -OutputDir。' }
  }
  $data = [IO.File]::ReadAllText((Join-Path $skill 'config.example.json')) | ConvertFrom-Json
  $data.league = $League.Trim()
  $se = $data.solvedExile
  $se.folders = @(@($dest, $src.DirectoryName) | Select-Object -Unique)
  $stem = $src.BaseName -replace '\s*\(\d+\)$',''
  $se.baseNames = @(@($Character, $stem) | Where-Object { $_ } | Select-Object -Unique)
  $se.baseClass = $root.Build.GetAttribute('className')
  $se.ascendancy = Get-Poe2Ascendancy $root.Build
  $se.minLevel = $summary.level
  $se.baseline = $baseline
  $se.bridge.folder = $dest
  $se.bridge.character = $Character
  $se.bridge.classLabels = @($ClassLabel)
  $se.bridge.enabled = [bool]$WithChrome
  $se.bridge.allowDiscardAfterBackup = $false
  $se.bridge.approvedTitles = @()
  $json = ConvertTo-Json -InputObject $data -Depth 10
  [void][IO.Directory]::CreateDirectory((Split-Path $baseline -Parent))
  [IO.File]::Copy($src.FullName, $baseline, $false)
  if ((Get-FileHash -LiteralPath $baseline -Algorithm SHA256).Hash -ne $digest) { throw '基线副本和原文件不一致，未创建角色绑定。' }
  $bytes = [Text.Encoding]::UTF8.GetBytes($json + [Environment]::NewLine)
  $stream = [IO.File]::Open($config, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
  try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
  Write-Output "已绑定 $($se.baseClass) / $($se.ascendancy) Lv$($se.minLevel) ，本机数据目录 $dest"
  if (!$root.Import.lastCharacterHash) { Write-Warning '该 XML 无角色标识，请确认它来自指定角色。不要在同一下载目录混用同名构筑。' }
  if ($WithChrome) {
    & $node (Join-Path $skill 'scripts\solved-exile\bridge.cjs') install
    if ($LASTEXITCODE -ne 0) { throw '已保留本地配置和原文件。请按使用说明排查扩展安装后重试 bridge.cjs install。' }
    Write-Output '在已登录 Solved Exile 的 Chrome 打开 chrome://extensions，开启开发者模式，加载上面生成的 Chrome 目录。'
  }
}
if ($InstallSkill) {
  if (!$exists) {
    [void][IO.Directory]::CreateDirectory($skills)
    $null = New-Item -ItemType Junction -Path $link -Target $skill -ErrorAction Stop
  }
  Write-Output "Codex 技能已链接到 $skill ，请保留项目目录，在新会话中使用。"
}
