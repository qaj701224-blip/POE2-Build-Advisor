<#
ninja-url.ps1 —— 生成"同阶段对照"用的 poe.ninja 链接

核心原则：对照的是**和玩家同一阶段**的人，不是榜首。榜首 90 多级、装备齐全，他们的配置对一个 50 级的玩家多半用不上。
poe.ninja 支持的筛选（2026-12-13 实测）：
  min-level / max-level    等级区间（poe.ninja 只收录 50 级以上的角色）
  timemachine=<快照>       开服早期的榜单快照：hour-3 / hour-6 / hour-12 / hour-18 / day-1（联赛越久选项可能越多，以页面下拉框为准）
                           从快照列表点进去的角色页（链接里带 ?timemachine=）显示的是当时的等级、天赋、装备、PoB 代码。
用法：
  .\ninja-url.ps1 -Skill 'Viper Strike'                       # 升华、等级默认读 PoB 存档
  .\ninja-url.ps1 -Class Assassin -Skill 'Viper Strike' -Level 55 [-Below 3] [-Above 5] [-Snapshot day-1]
输出三条链接：
  [1] 同阶段·开服早期快照：同等级段、大家都还没什么钱时的配置。剧情 / 刚开图阶段首选。
  [2] 同阶段·当前榜单：现在正好在这个等级段的人。联赛开了很久以后，这里会混进有钱人的小号（装备好得不真实），要留意。
  [3] 方向参考·全部等级：只用来看"以后会变成什么样"，不能当成现在的建议。
打开后先看 "Found N characters"：少于 30 人就放宽等级区间（-Below / -Above），或换一个更晚的快照。
#>
param(
  [string]$Class = '', [string]$Skill = '', [int]$Level = 0, [int]$Below = 3, [int]$Above = 5,
  [string]$Snapshot = 'day-1', [string]$LeagueSlug = '', [string]$Build = ''
)
. "$PSScriptRoot\poe2-lib.ps1"

if (-not $Class -or $Level -le 0) {
  try {
    $spec = Get-PobSpec (Resolve-Poe2Build $Build)
    if (-not $Class) { $Class = if ($spec.ascendancy -and $spec.ascendancy -ne 'None') { $spec.ascendancy } else { $spec.class } }
    if ($Level -le 0) { $Level = [int]$spec.level }
  } catch { if (-not $Class -or $Level -le 0) { throw "读不到 PoB 存档，请用 -Class <升华英文名> -Level <等级> 指定：$($_.Exception.Message)" } }
}
if (-not $LeagueSlug) { $LeagueSlug = Get-Poe2CfgValue 'ninjaLeague' (($Poe2.League.ToLower()) -replace '[^a-z0-9]', '') }

if (!$LeagueSlug) { throw '请先确认 config.json 的 league 或指定 -LeagueSlug。' }
function Get-Q([hashtable]$extra) {
  $q = New-Object System.Collections.Generic.List[string]
  $q.Add('class=' + ([Uri]::EscapeDataString($Class) -replace '%20', '+'))
  if ($Skill) { $q.Add('skills=' + ([Uri]::EscapeDataString($Skill) -replace '%20', '+')) }
  foreach ($k in 'timemachine', 'min-level', 'max-level') { if ($extra.ContainsKey($k)) { $q.Add("$k=$($extra[$k])") } }
  "https://poe.ninja/poe2/builds/$LeagueSlug`?" + ($q -join '&')
}

$lo = [Math]::Max(50, $Level - $Below); $hi = [Math]::Max($lo, $Level + $Above)
"== 玩家：$Class  Lv$Level（等级以玩家现在的为准，存档旧了就用 -Level 指定）   主技能：$(if ($Skill) { $Skill } else { '（没指定，只按升华筛；建议加 -Skill）' })   联赛代号：$LeagueSlug"
if ($Level -lt 50) {
  "!! poe.ninja 只收录 50 级以上的角色，Lv$Level 没有同阶段数据。"
  "   这个阶段按 PoB + 技能说明 + 阶段通用原则（references\10-stages.md）给建议；下面的链接只作方向参考，要跟玩家说明。"
  "[3] 方向参考·全部等级：$(Get-Q @{})"
  return
}
"同阶段等级区间：$lo ~ $hi"
"[1] 同阶段·开服早期快照（$Snapshot）：$(Get-Q @{ 'timemachine' = $Snapshot; 'min-level' = $lo; 'max-level' = $hi })"
"[2] 同阶段·当前榜单：$(Get-Q @{ 'min-level' = $lo; 'max-level' = $hi })"
"[3] 方向参考·全部等级（只看以后的方向）：$(Get-Q @{})"
"打开后先看 Found N characters；少于 30 人就放宽区间或换快照。抽样角色时保留链接里的 ?timemachine=（去掉 # 后面的部分即可）。"
