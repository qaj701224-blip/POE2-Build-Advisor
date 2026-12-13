<#
setup-check.ps1 —— 第一次使用前的环境自检（不修改个人配置，可生成本地缓存）

检查：PowerShell 版本、脚本是否被 Windows 锁定、config.json、PoB 安装与版本、天赋树数据、PoB 存档、
     角色 API 数据（poe_api_response.json）、GitHub / poe.ninja 网络、中文字体、天赋树缓存。
默认只检查本机。-Online 仅在需要时检查公开资源和更新交易词缀缓存。
#>
param([switch]$Online)
$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$ok = 0; $bad = 0; $warn = 0
function Pass($m) { Write-Output "  [OK]   $m"; $script:ok++ }
function Fail($m, $fix) { Write-Output "  [缺]   $m"; Write-Output "         → $fix"; $script:bad++ }
function Warn($m, $fix) { Write-Output "  [注意] $m"; if ($fix) { Write-Output "         → $fix" }; $script:warn++ }

Write-Output "== 1. 基础环境"
if ($PSVersionTable.PSVersion.Major -ge 5) { Pass "PowerShell $($PSVersionTable.PSVersion)" } else { Fail "PowerShell 版本太旧：$($PSVersionTable.PSVersion)" '需要 Windows 自带的 PowerShell 5.1 或更高' }
$blocked = @(Get-ChildItem $root -Recurse -File -Include *.ps1, *.js, *.cjs | Where-Object { Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue })
if ($blocked.Count -eq 0) { Pass '脚本没有被 Windows 标记为"来自网络"' } else { Fail "$($blocked.Count) 个文件被 Windows 标记为来自网络（解压的压缩包常见）" "请核验来源和受影响文件，不批量解除锁定。" }
if (Test-Path "$env:WINDIR\Fonts\msyh.ttc") { Pass '中文字体 Microsoft YaHei（画路线图用）' } else { Warn '没找到 Microsoft YaHei 字体，路线图里的中文可能显示成方块' '' }

Write-Output "== 2. 配置文件 config.json"
$cfgPath = Join-Path $root 'config.json'
if (-not (Test-Path $cfgPath)) {
  Warn '没有 config.json，仍可指定 XML 读取' '首次配置请运行仓库根目录的 install.ps1，或复制 config.example.json 后自行编辑。'
}
. "$PSScriptRoot\poe2-lib.ps1"
$ErrorActionPreference = 'Continue'
"  联赛 league = $($Poe2.League)" | Write-Output
if (!$Poe2.League) { Warn '未指定联赛，市集功能暂不可用' '改成用户正在玩的联赛英文名，例如 "Conquerors of Wraeclast"（市集链接会用到）' } else { Pass "联赛：$($Poe2.League)" }

Write-Output "== 3. Solved Exile 与 PoB2"
$latestExport = $null
if ($Poe2Cfg.solvedExile.baseNames) {
  try {
    $latestExport = Get-SolvedExileExport -ErrorAction Stop
    if ($latestExport) {
      $summary = (Read-Poe2Xml ([IO.File]::ReadAllText($latestExport.FullName))).PathOfBuilding2.Build
      Pass ("Solved Exile  {0} / {1} Lv{2}  {3:yyyy-MM-dd HH:mm:ss}  {4}" -f $summary.className, $summary.ascendClassName, $summary.level, $latestExport.LastWriteTime, $latestExport.FullName)
      if ($latestExport.LastWriteTime -lt (Get-Date).AddDays(-1)) { Warn '导出已有一天以上' '如已换装，网页重新导入后再下载。' }
    } else { Warn '未找到登记的 Solved Exile XML' '在网页重新导入角色，再选择「分享 → 更多导出选项 → 下载 .xml」。仍可分析 PoB 备份。' }
  } catch { Fail 'Solved Exile 的存档有冲突' $_.Exception.Message }
}
Write-Output '  PoB2 供天赋计算和备用存档使用'
if ($Poe2.PobDir) {
  Pass "PoB 目录：$($Poe2.PobDir)"
  $man = Join-Path $Poe2.PobDir 'manifest.xml'
  if (Test-Path $man) { $v = [regex]::Match([IO.File]::ReadAllText($man), 'number="([^"]+)"').Groups[1].Value; Pass "PoB 版本：$v" }
  $trees = @(Get-ChildItem (Join-Path $Poe2.PobDir 'TreeData') -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\d+_\d+$' } | ForEach-Object Name)
  if ($trees -contains '1_0') { Pass "天赋树数据 1_0（共 $($trees -join ', ')）" } else { Warn '没有 1.0 天赋树数据（TreeData\1_0）' 'PoB 里点 Check for Update 升级到 0.25.0 以上' }
} else {
  Warn '未安装 PoB2，仍可读取 Solved Exile XML，天赋规划暂不可用' '安装：https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases（Setup.exe 或 Portable.zip）；装在别处就在 config.json 填 "pobDir"'
}
if ($Poe2.BuildsDir -and (Test-Path -LiteralPath $Poe2.BuildsDir)) {
  $builds = @(Get-ChildItem -LiteralPath $Poe2.BuildsDir -Filter *.xml -File -Recurse | Sort-Object LastWriteTime -Descending)
  if ($builds.Count) { Pass "PoB 存档 $($builds.Count) 个，最近的：$($builds[0].Name)（$($builds[0].LastWriteTime.ToString('yyyy-MM-dd HH:mm'))）" } else { Warn 'PoB 备用存档文件夹是空的' '在 PoB 里 Import/Export Build → Character Import 导入角色，然后 Save' }
  $cb = Get-Poe2CfgValue 'build' ''
  if ($cb) { if (Test-Path -LiteralPath $(if ([IO.Path]::IsPathRooted($cb)) { $cb } else { Join-Path $Poe2.BuildsDir $cb })) { Pass "config 指定的存档：$cb" } else { Fail "config 指定的存档不存在：$cb" '改成 Builds 文件夹里真实存在的文件名' } } else { Warn 'config.json 没指定 build，只有一个存档时才自动选中' '确认是用户的角色存档后，把文件名填进 build' }
} elseif ($Poe2.PobDir) { Warn "找不到 PoB 存档文件夹：$($Poe2.BuildsDir)" '先打开一次 PoB 并保存一个存档；文档文件夹不在默认位置时在 config.json 填 "buildsDir"' }
if ($Poe2.ApiDump -and (Test-Path $Poe2.ApiDump)) {
  try { $ch = ([IO.File]::ReadAllText($Poe2.ApiDump, [Text.Encoding]::UTF8) | ConvertFrom-Json).character; if (!$ch.name -or !$ch.PSObject.Properties['equipment']) { throw '角色列表' }; Pass ("角色 API 数据：{0} / {1} / Lv{2}（{3}）" -f $ch.name, $ch.class, $ch.level, (Get-Item $Poe2.ApiDump).LastWriteTime.ToString('yyyy-MM-dd HH:mm')) }
  catch { Warn 'poe_api_response.json 不是角色数据（最后一次 API 请求可能是角色列表）' '在 PoB 里重新导入一次角色（选中角色后点 Import）' }
 } else { Warn '没有 API 快照，可只读 XML' '若需检查装备和宝石需求，请重新导入角色。' }

if ($Online) {
Write-Output "== 4. 网络（只测公开地址）"
foreach ($u in @(@('GitHub（词缀编号表、PoB 版本）', $Poe2.Ee2StatsUrl), @('GitHub API', 'https://api.github.com/repos/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases?per_page=1'))) {
  try { $r = Invoke-WebRequest -UseBasicParsing -Uri $u[1] -Method Head -TimeoutSec 15 -Headers @{ 'User-Agent' = 'poe2-toolkit-setup-check' }; Pass "$($u[0]) 可访问" }
  catch { Fail "$($u[0]) 访问失败：$($_.Exception.Message)" '检查网络或代理；GitHub 打不开时词缀表和 PoB 版本检查会失败' }
}
}
Write-Output "== 5. 预热缓存"
if ($Poe2.PobDir -and $trees -contains '1_0') { try { $t = Measure-Command { $tr = Get-Poe2Tree }; Pass ("天赋树缓存：{0} 个节点，用时 {1:N1} 秒" -f $tr.nodes.Count, $t.TotalSeconds) } catch { Fail "天赋树解析失败：$($_.Exception.Message)" '确认 PoB 版本 ≥ 0.25.0' } }
if ($Online) { try { $null = Get-Poe2TradeStats; Pass '市集词缀编号表已缓存' } catch { Warn "词缀编号表下载失败：$($_.Exception.Message)" '网络恢复后重跑；trade-link 会用到' }

}
Write-Output ("结果：通过 {0} 项，缺 {1} 项，注意 {2} 项。" -f $ok, $bad, $warn)
Write-Output '检查本地 XML 无需联网。重新导入并下载后，下一次分析会重新选择最新的匹配文件。'
