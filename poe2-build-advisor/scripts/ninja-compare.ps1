<#
ninja-compare.ps1 —— 把 poe.ninja 对照组（应是同阶段玩家，用 ninja-url.ps1 的同阶段链接抽样）的天赋统计和你的存档逐点对比

输入：本地汇总统计 ROWS（存成文本文件，空格分隔的 id:总人数:武器组1:武器组2）
用法：
  .\ninja-compare.ps1 -Rows ..\sample-rows.txt -Total 22
  .\ninja-compare.ps1 -Rows x.txt -Total 22 -Build MyChar.xml -Ascendancy Assassin   # 不写 -Build 用默认存档
输出：A 升华对比 / B 对照组 >=40% 点了而你没有的大点（附距离）/ C 你的大点在对照组的采用率 / D 对照组 >=60% 的小点
下一步：从 B 里挑大点写进 plans\*.json，再用 tree-plan.ps1 算路径、出图、出 PoB 存档。
#>
param([Parameter(Mandatory)][string]$Rows, [int]$Total = 22, [string]$Build = '', [string]$Ascendancy = '')
. "$PSScriptRoot\poe2-lib.ps1"
$tree = Get-Poe2Tree
$buildFile = Resolve-Poe2Build $Build
$spec = Get-PobSpec $buildFile
$parts = Split-PobSpec $tree $spec
if (-not $Ascendancy) { $Ascendancy = $spec.ascendancy }
$mine = New-IntSet $spec.all
$blocked = New-IntSet (@($spec.ws1) + @($spec.ws2))

# 从主天赋出发的距离（不借武器组的点）
$dist = @{}; $q = New-Object System.Collections.Generic.Queue[int]
foreach ($a in $parts.main) { $dist[$a] = 0; $q.Enqueue($a) }
while ($q.Count) { $u = $q.Dequeue(); foreach ($v in $tree.adj[$u]) { if ($dist.ContainsKey($v) -or $blocked.Contains($v)) { continue }; $nv = $tree.nodes[$v]; if ($nv.asc -or $nv.classStart) { continue }; $dist[$v] = $dist[$u] + 1; $q.Enqueue($v) } }

$cnt = @{}
foreach ($tok in ((Get-Content -LiteralPath $Rows -Raw).Trim() -split '\s+')) { if ($tok -notmatch '^\d+:') { continue }; $pp = $tok -split ':'; $cnt[[int]$pp[0]] = @([int]$pp[1], [int]$pp[2], [int]$pp[3]) }
function Row([int]$id) {
  $nd = $tree.nodes[$id]; $cc = $cnt[$id]; if (-not $cc) { $cc = @(0, 0, 0) }
  $where = if ($parts.ws1.Contains($id)) { 'mine:WS1' } elseif ($parts.ws2.Contains($id)) { 'mine:WS2' } elseif ($mine.Contains($id)) { 'mine' } elseif ($dist.ContainsKey($id)) { "dist=$($dist[$id])" } else { 'far' }
  $stt = $nd.stats; if ($stt.Length -gt 140) { $stt = $stt.Substring(0, 140) + '...' }
  '{0,5} {1,-8} {2,-30} top {3,2}/{4} (ws1 {5,2} ws2 {6,2})  {7,-9} | {8}' -f $id, $nd.type, $nd.name, $cc[0], $Total, $cc[1], $cc[2], $where, $stt
}
"== 你的存档：{0}  共 {1} 点（主 {2} / 武器组 {3}+{4} / 升华 {5}）" -f (Split-Path $buildFile -Leaf), $spec.all.Count, $parts.main.Count, $parts.ws1.Count, $parts.ws2.Count, $parts.asc.Count
"`n== A. 升华（$Ascendancy）"
$tree.nodes.Values | Where-Object { $_.asc -eq $Ascendancy -and $_.name -and ($cnt.ContainsKey($_.id) -or $mine.Contains($_.id)) } | Sort-Object { if ($cnt[$_.id]) { -$cnt[$_.id][0] } else { 0 } } | ForEach-Object { Row $_.id }
"`n== B. 对照组 >=40% 点了、你没有的大点 / 基石 / 珠宝孔"
$cnt.Keys | Where-Object { $tree.nodes.ContainsKey($_) -and $tree.nodes[$_].type -in 'notable', 'keystone', 'jewel' -and -not $tree.nodes[$_].asc -and -not $mine.Contains($_) -and $cnt[$_][0] -ge [math]::Ceiling($Total * 0.4) } | Sort-Object { -$cnt[$_][0] } | ForEach-Object { Row $_ }
"`n== C. 你已点的大点，对照组有多少人也点"
$mine | Where-Object { $tree.nodes.ContainsKey($_) -and $tree.nodes[$_].type -in 'notable', 'keystone', 'jewel' -and -not $tree.nodes[$_].asc } | Sort-Object { if ($cnt[$_]) { $cnt[$_][0] } else { 0 } } | ForEach-Object { Row $_ }
"`n== D. 对照组 >=60% 点了、你没有的小点"
$cnt.Keys | Where-Object { $tree.nodes.ContainsKey($_) -and $tree.nodes[$_].type -eq 'small' -and -not $mine.Contains($_) -and $cnt[$_][0] -ge [math]::Ceiling($Total * 0.6) } | Sort-Object { -$cnt[$_][0] } | ForEach-Object { Row $_ }
