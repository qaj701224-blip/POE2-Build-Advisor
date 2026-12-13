<#
pob-status.ps1 —— PoB (PoE2) 更新检查 + 角色技能支持情况

检查：本地版本 / 正式版 (master) / beta 版 / dev 分支新提交；你身上每个技能、辅助在 本地 / beta / dev 里有没有数据。
数据：GitHub 公开仓库 PathOfBuildingCommunity/PathOfBuilding-PoE2（raw + API，未登录每小时 60 次）。
用法：  .\pob-status.ps1            # 技能列表取自 poe_api_response.json
        .\pob-status.ps1 -Skills 'Viper Strike','Blade of Night'
结论怎么用：
  - beta 有、本地没有 → 在 PoB 的 Options 里勾 "Opt-in to weekly beta test builds"，再点 Check for Update（beta 每周二推送）
  - 只有 dev 有 → 等下一次 beta / 正式版
#>
param([string[]]$Skills = @(), [switch]$NoDownload)
. "$PSScriptRoot\poe2-lib.ps1"
Assert-Poe2Pob
$repo = 'PathOfBuildingCommunity/PathOfBuilding-PoE2'
$raw = "https://raw.githubusercontent.com/$repo"
function Get-Web([string]$u) { (Invoke-WebRequest -UseBasicParsing -Uri $u -Headers @{ 'User-Agent' = 'poe2-helper' }).Content }

$man = [IO.File]::ReadAllText((Join-Path $Poe2.PobDir 'manifest.xml'))
$localVer = [regex]::Match($man, 'Version branch="([^"]+)" number="([^"]+)"')
"本地 PoB：{0} ({1})" -f $localVer.Groups[2].Value, $localVer.Groups[1].Value
$masterVer = [regex]::Match((Get-Web "$raw/master/manifest.xml"), 'number="([^"]+)"').Groups[1].Value
$betaVer = [regex]::Match((Get-Web "$raw/beta/manifest.xml"), 'number="([^"]+)"').Groups[1].Value
$rel = (Get-Web "https://api.github.com/repos/$repo/releases?per_page=1") | ConvertFrom-Json | Select-Object -First 1
"正式版：{0}（{1} 发布）   beta：{2}" -f $masterVer, ([datetime]$rel.published_at).ToLocalTime().ToString('yyyy-MM-dd HH:mm'), $betaVer
$since = ([datetime]$rel.published_at).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$commits = (Get-Web "https://api.github.com/repos/$repo/commits?sha=dev&since=$since&per_page=100") | ConvertFrom-Json
"dev 分支自正式版以来：{0} 个提交（最新 {1}）" -f @($commits).Count, $(if (@($commits).Count) { ([datetime]$commits[0].commit.committer.date).ToLocalTime().ToString('yyyy-MM-dd HH:mm') } else { '-' })
$hot = @($commits | Where-Object { $_.commit.message -match '(?i)export|skill|assassin|shadow|poison|impale|dagger|1\.0' } | Select-Object -First 12)
foreach ($c in $hot) { "   {0}  {1}" -f ([datetime]$c.commit.committer.date).ToLocalTime().ToString('MM-dd HH:mm'), ($c.commit.message -split "`n")[0] }

# ---------- 技能支持情况 ----------
if (-not $Skills -and (!$Poe2.ApiDump -or !(Test-Path -LiteralPath $Poe2.ApiDump))) {
  Write-Output '未指定技能，也没有本地 API 快照。请用 -Skills 传入英文技能名以检查支持情况。'
  return
}
if (-not $Skills) {
  $api = [IO.File]::ReadAllText($Poe2.ApiDump, [Text.Encoding]::UTF8) | ConvertFrom-Json
  $Skills = @($api.character.skills | ForEach-Object { @($_) + @($_.socketedItems | Where-Object { $_ }) } | ForEach-Object { $_.typeLine } | Select-Object -Unique)
}
if (-not $Skills) { Write-Output '本地快照没有技能列表，请用 -Skills 指定技能。'; return }
$files = 'act_dex', 'act_int', 'act_str', 'sup_dex', 'sup_int', 'sup_str', 'other'
function Get-SkillNames([string]$branch) {
  $dir = Join-Path $Poe2.CacheDir "pob-$branch"
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
  $names = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($fn in $files) {
    $p = Join-Path $dir "$fn.lua"
    $stale = -not (Test-Path $p) -or ((Get-Date) - (Get-Item $p).LastWriteTime).TotalHours -gt 6
    if ($stale -and -not $NoDownload) { Invoke-WebRequest -UseBasicParsing -Uri "$raw/$branch/src/Data/Skills/$fn.lua" -OutFile $p }
    if (Test-Path $p) { foreach ($m in [regex]::Matches([IO.File]::ReadAllText($p), '\n\tname = "([^"]+)"')) { [void]$names.Add($m.Groups[1].Value) } }
  }
  return ,$names
}
$localNames = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($fn in $files) { $p = Join-Path $Poe2.PobDir "Data\Skills\$fn.lua"; if (Test-Path $p) { foreach ($m in [regex]::Matches([IO.File]::ReadAllText($p), '\n\tname = "([^"]+)"')) { [void]$localNames.Add($m.Groups[1].Value) } } }
$betaNames = Get-SkillNames 'beta'
$devNames = Get-SkillNames 'dev'
""
"{0,-28} {1,-6} {2,-6} {3,-6}" -f '技能 / 辅助', '本地', 'beta', 'dev'
$missingLocal = 0; $inBeta = 0
foreach ($s in $Skills) {
  $l = $localNames.Contains($s); $b = $betaNames.Contains($s); $d = $devNames.Contains($s)
  if (-not $l) { $missingLocal++; if ($b) { $inBeta++ } }
  "{0,-28} {1,-6} {2,-6} {3,-6}" -f $s, $(if ($l) { '有' } else { '-' }), $(if ($b) { '有' } else { '-' }), $(if ($d) { '有' } else { '-' })
}
""
if ($missingLocal -eq 0) { '结论：本地 PoB 已支持全部技能。' }
elseif ($inBeta -gt 0) { "结论：本地缺 $missingLocal 个，其中 $inBeta 个 beta 已有 → 在 PoB 的 Options 勾选 weekly beta，再 Check for Update。" }
else { "结论：本地缺 $missingLocal 个，beta 也没有，只有 dev 有 → 等下一次 beta（每周二）或正式版。" }
