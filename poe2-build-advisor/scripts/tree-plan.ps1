<#
tree-plan.ps1 —— 天赋规划一条龙：算路径 → PoB 对比存档 → 路线图 / 放大图

规划写在 plans\*.json（目标大点、顺序、中文/英文说明、武器组目标、升华调整），换规划只改 JSON。
用法：
  .\tree-plan.ps1 -Plan example-assassin-viper-strike                              # 只打印每步路径和点数
  .\tree-plan.ps1 -Plan example-assassin-viper-strike -OutBuild "$env:USERPROFILE\Documents\Path of Building (PoE2)\Builds\MyChar-plan.xml"
  .\tree-plan.ps1 -Plan example-assassin-viper-strike -OutPng ..\talent-route.png  # 全图路线图（右侧带加点顺序和升华小图）
  .\tree-plan.ps1 -Plan example-assassin-viper-strike -OutPng ..\step2.png -ZoomStep 2          # 第 2 步放大图
  .\tree-plan.ps1 ... -Zoom -ZoomX 9050 -ZoomY -380 -ZoomSpan 1150 -MarkBad 44322 -MarkBadText1 "你刚才看的：替身" -MarkBadText2 "不在计划里，别点"
  -Build 指定当前角色存档（默认用规划里的 build，没有就用 config.json 的 build，再没有就要求唯一存档）；-Level 指定当前等级（用来估算"约几级点完"）。
规则：
  - 主天赋路径不借武器组的点（武器组点只在切到该武器组时生效）；武器组目标在"主天赋 + 本武器组"上找路。
  - PoB 对比存档：两棵树（当前 / 规划）保留武器组和原有备注，默认显示当前树；勾 Compare 选规划树 → 亮绿 = 要点的；节点悬停有英文备注。
  - 图上位置与游戏一致（起点在左下）；游戏提示框括号里的英文名 = 图上名字。
  - 使用 Markdown 绝对路径展示本地路线图。
#>
param(
  [Parameter(Mandatory)][string]$Plan,
  [string]$Build = '', [string]$OutBuild = '', [string]$OutPng = '', [int]$Level = 0,
  [switch]$Zoom, [int]$ZoomStep = 0, [double]$ZoomX = 0, [double]$ZoomY = 0, [double]$ZoomSpan = 1000,
  [int]$MarkBad = 0, [string]$MarkBadText1 = '', [string]$MarkBadText2 = '',
  [string]$Title1 = '', [string]$Title2 = ''
)
. "$PSScriptRoot\poe2-lib.ps1"

$planPath = if (Test-Path -LiteralPath $Plan) { (Get-Item -LiteralPath $Plan).FullName } else { Join-Path $PSScriptRoot "plans\$Plan.json" }
$cfg = [IO.File]::ReadAllText($planPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
$buildName = if ($Build) { $Build } elseif ($cfg.PSObject.Properties['build']) { $cfg.build } else { '' }
$buildFile = Resolve-Poe2Build $buildName
$tree = Get-Poe2Tree
$nodes = $tree.nodes; $edges = $tree.edges
$spec = Get-PobSpec $buildFile
$parts = Split-PobSpec $tree $spec
$setMain = $parts.main; $setWs1 = $parts.ws1; $setWs2 = $parts.ws2; $setAsc = $parts.asc
$lvBase = if ($Level -gt 0) { $Level } elseif ($cfg.baseLevel) { [int]$cfg.baseLevel } else { $spec.level }

# ================= 路径 =================
$alloc = New-IntSet $setMain
$blockWs = New-IntSet (@($spec.ws1) + @($spec.ws2))
$planNode = @{}; $steps = @(); $cum = 0; $k = 0
foreach ($st in $cfg.steps) {
  $k++
  $p = Find-Poe2Path $tree $alloc $blockWs ([int]$st.id)
  foreach ($n in $p) { [void]$alloc.Add($n); $planNode[$n] = $k }
  $cum += $p.Count
  $steps += [pscustomobject]@{ k = $k; id = [int]$st.id; name = $nodes[[int]$st.id].name; phase = $st.phase; zh = $st.zh; en = $st.en; top = $st.top; cost = $p.Count; cum = $cum; lv = $lvBase + $cum; path = $p }
  "STEP {0,2} {1,-24} cost {2}  cum {3,2}  ~Lv{4}  nodes {5}" -f $k, $nodes[[int]$st.id].name, $p.Count, $cum, ($lvBase + $cum), ($p -join ',')
}
$wsFuture = @{}; $wsTargets = @(); $wsCost = @{ 1 = 0; 2 = 0 }
foreach ($wsn in 1, 2) {
  $seed = New-IntSet $alloc
  foreach ($i in $(if ($wsn -eq 1) { $spec.ws1 } else { $spec.ws2 })) { [void]$seed.Add($i) }
  $blk = New-IntSet $(if ($wsn -eq 1) { $spec.ws2 } else { $spec.ws1 })
  foreach ($t in @($cfg.weaponSets | Where-Object { $_ -and [int]$_.ws -eq $wsn })) {
    $p = Find-Poe2Path $tree $seed $blk ([int]$t.id)
    foreach ($n in $p) { [void]$seed.Add($n); $wsFuture[$n] = $wsn }
    $wsCost[$wsn] += $p.Count
    $wsTargets += [pscustomobject]@{ id = [int]$t.id; ws = $wsn; name = $nodes[[int]$t.id].name; zh = $t.zh; en = $t.en; top = $t.top; cost = $p.Count }
    "WS{0} {1,-24} cost {2}" -f $wsn, $nodes[[int]$t.id].name, $p.Count
  }
}
$ascCfg = $cfg.ascendancy; $ascRemove = @(); $ascAlt = @{}; $ascAll = @(); $ascKeep = New-Object System.Collections.Generic.HashSet[int]
if ($ascCfg) {
  $ascRemove = @($ascCfg.remove | ForEach-Object { [int]$_ })
  foreach ($i in $setAsc) { if ($ascRemove -notcontains $i) { [void]$ascKeep.Add($i) } }
  foreach ($t in @($ascCfg.alternatives)) {
    $p = Find-Poe2Path $tree $ascKeep $null ([int]$t) -Ascendancy $ascCfg.name
    foreach ($n in $p) { $ascAlt[$n] = [int]$t }
    "ASC alt {0}: {1}" -f $nodes[[int]$t].name, (($p | ForEach-Object { $nodes[$_].name }) -join ' -> ')
  }
  $ascAll = @($nodes.Values | Where-Object { $_.asc -eq $ascCfg.name -and $_.x -ne $null -and -not $_.onlyImage })
}
"TOTAL main points: $($planNode.Count)"

# ================= PoB 对比存档 =================
$noteMap = [ordered]@{}
foreach ($st in $steps) { $noteMap["$($st.id)"] = 'STEP {0}/{1} ({2} pts, {3}): {4}. {5}' -f $st.k, $steps.Count, $st.cost, $(if ($st.phase -eq 'A') { 'now' } else { 'after gear switch' }), $st.en, $st.top }
foreach ($t in $wsTargets) { $noteMap["$($t.id)"] = 'WEAPON SET {0} later ({1} pts on path): {2}. {3}' -f $(if ($t.ws -eq 1) { 'I' } else { 'II' }), $t.cost, $t.en, $t.top }
if ($ascCfg) {
  $noteMap["$($ascRemove[-1])"] = 'ASCENDANCY: ' + $ascCfg.en
  foreach ($a in @($ascCfg.alternatives)) { $noteMap["$a"] = 'ASCENDANCY alternative: ' + $ascCfg.altTop."$a" }
}
if ($cfg.weaponSets | Where-Object { $_ -and $_.ws -notin 1,2 }) { throw '仅支持规划第 1、2 武器组。' }
if ($OutBuild) {
  $outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutBuild)
  if ($outputPath -eq $buildFile -or (Test-Path -LiteralPath $outputPath)) { throw '输出必须是新的文件，请保留原存档。' }
  $doc = Read-Poe2Xml $spec.rawXml
  $treeEl = $doc.PathOfBuilding2.Tree
  $current = $treeEl.SelectNodes('Spec')[[math]::Max(0, [int]$treeEl.activeSpec - 1)]
  $planned = $current.CloneNode($true)
  $planned.SetAttribute('title', ('Plan +{0}' -f $planNode.Count))
  $planned.SetAttribute('nodes', ((@($spec.all) + @($planNode.Keys) | Select-Object -Unique) -join ','))
  $notes = $planned.SelectSingleNode('Notes')
  if (!$notes) { $notes = $planned.AppendChild($doc.CreateElement('Notes')) }
  foreach ($kv in $noteMap.GetEnumerator()) {
    $note = $notes.SelectSingleNode("Note[@nodeId='$($kv.Key)']")
    if (!$note) { $note = $notes.AppendChild($doc.CreateElement('Note')); $note.SetAttribute('nodeId', $kv.Key) }
    $note.InnerText = ($note.InnerText + ' ' + $kv.Value).Trim()
  }
  [void]$treeEl.AppendChild($planned)
  $stream = [IO.File]::Open($outputPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
  try { $doc.Save($stream) } finally { $stream.Dispose() }
  "written PoB compare build: $OutBuild  (specs: Current Lv$($spec.level) / Plan +$($planNode.Count))"
}
if (-not $OutPng) { return }
$OutPng = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutPng)
if ($OutPng -notmatch '\.png$' -or (Test-Path -LiteralPath $OutPng)) { throw "请为路线图指定新的 .png 文件名。" }

# ================= 画图 =================
Add-Type -AssemblyName System.Drawing
$isZoom = $Zoom.IsPresent -or $ZoomStep -gt 0
if ($ZoomStep -gt 0) {
  $zs = $steps[$ZoomStep - 1]
  $zsIds = @($zs.path)
  foreach ($pn0 in $zs.path) { foreach ($v0 in $tree.adj[$pn0]) { if ($setMain.Contains($v0) -or ($planNode.ContainsKey($v0) -and $planNode[$v0] -lt $ZoomStep)) { $zsIds += $v0 } } }
  $zx = @($zsIds | ForEach-Object { $nodes[$_].x }); $zy = @($zsIds | ForEach-Object { $nodes[$_].y })
  $ZoomX = ($zx | Measure-Object -Average).Average; $ZoomY = ($zy | Measure-Object -Average).Average
  $ext = [math]::Max((($zx | Measure-Object -Maximum).Maximum - ($zx | Measure-Object -Minimum).Minimum), (($zy | Measure-Object -Maximum).Maximum - ($zy | Measure-Object -Minimum).Minimum))
  $ZoomSpan = [math]::Max(950, $ext * 0.6 + 500)
  if (-not $Title1) { $Title1 = '放大图：第 {0} 步 {1}（{2} 点）' -f $ZoomStep, $zs.name, $zs.cost }
  if (-not $Title2) { $Title2 = '游戏提示框括号里的英文名就是图上的名字。金色 = 你已经点了的，蓝/紫 = 接下来要点的，灰字 = 不点的大点（只用来对照位置）。' }
}
$startNode = $nodes.Values | Where-Object { $_.classes -match $spec.class } | Select-Object -First 1
if ($isZoom) {
  $minX = $ZoomX - $ZoomSpan; $maxX = $ZoomX + $ZoomSpan; $minY = $ZoomY - $ZoomSpan * 0.62; $maxY = $ZoomY + $ZoomSpan * 0.62
} else {
  $focus = @(); $focus += $setMain; $focus += $spec.ws1; $focus += $spec.ws2; $focus += $planNode.Keys; $focus += $wsFuture.Keys
  if ($startNode) { $focus += $startNode.id }
  $fx = $focus | ForEach-Object { $nodes[$_].x }; $fy = $focus | ForEach-Object { $nodes[$_].y }
  $pad = 420
  $minX = ($fx | Measure-Object -Minimum).Minimum - $pad; $maxX = ($fx | Measure-Object -Maximum).Maximum + $pad
  $minY = ($fy | Measure-Object -Minimum).Minimum - $pad; $maxY = ($fy | Measure-Object -Maximum).Maximum + $pad
}
$s = 2000 / ($maxX - $minX); if (($maxY - $minY) * $s -gt 1700) { $s = 1700 / ($maxY - $minY) }
$top = 110
$mainW = [int](($maxX - $minX) * $s); $mainH = [int](($maxY - $minY) * $s)
$panelW = if ($isZoom) { 0 } else { 860 }
$imgW = $mainW + $panelW; $imgH = if ($isZoom) { $mainH + $top + 20 } else { [math]::Max($mainH + $top + 20, 1750) }
function TX($xv) { [single](($xv - $minX) * $s) }
function TY($yv) { [single](($yv - $minY) * $s + $top) }

$bmp = New-Object System.Drawing.Bitmap($imgW, $imgH)
$gr = [System.Drawing.Graphics]::FromImage($bmp)
$gr.SmoothingMode = 'AntiAlias'; $gr.TextRenderingHint = 'AntiAliasGridFit'
$COL = @{
  bg = [Drawing.Color]::FromArgb(11, 15, 22); dimL = [Drawing.Color]::FromArgb(48, 54, 68); dimN = [Drawing.Color]::FromArgb(62, 70, 86)
  gold = [Drawing.Color]::FromArgb(226, 198, 128); ws1 = [Drawing.Color]::FromArgb(255, 140, 58); ws2 = [Drawing.Color]::FromArgb(90, 225, 110)
  A = [Drawing.Color]::FromArgb(70, 210, 255); B = [Drawing.Color]::FromArgb(196, 146, 255); red = [Drawing.Color]::FromArgb(255, 72, 72)
  text = [Drawing.Color]::FromArgb(238, 238, 238); sub = [Drawing.Color]::FromArgb(172, 178, 190); box = [Drawing.Color]::FromArgb(215, 11, 15, 22)
}
$gr.Clear($COL.bg)
$fontT = New-Object Drawing.Font('Microsoft YaHei UI', 26, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
$fontH = New-Object Drawing.Font('Microsoft YaHei UI', 21, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
$fontL = New-Object Drawing.Font('Microsoft YaHei UI', 17, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
$fontS = New-Object Drawing.Font('Microsoft YaHei UI', 15, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
$fontN = New-Object Drawing.Font('Arial', 17, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
$fontN2 = New-Object Drawing.Font('Arial', 14, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
function Brush($cc) { New-Object Drawing.SolidBrush($cc) }
function PenOf($cc, [single]$wd, [bool]$dash = $false) { $pp = New-Object Drawing.Pen($cc, $wd); $pp.StartCap = 'Round'; $pp.EndCap = 'Round'; if ($dash) { $pp.DashStyle = 'Dash' }; $pp }
function InView($nd) { $nd.x -ne $null -and -not $nd.asc -and -not $nd.onlyImage -and $nd.x -ge $minX -and $nd.x -le $maxX -and $nd.y -ge $minY -and $nd.y -le $maxY }
function Draw-Edge($ea, $eb, $pen) {
  $na = $nodes[$ea]; $nb = $nodes[$eb]
  if ($na.group -eq $nb.group -and $na.orbit -eq $nb.orbit -and $na.orbit -gt 0) {
    $rr = $na.r * $s
    $d1 = $na.angle * 180 / [math]::PI; $d2 = $nb.angle * 180 / [math]::PI
    $sw = $d2 - $d1; while ($sw -gt 180) { $sw -= 360 }; while ($sw -le -180) { $sw += 360 }
    $gr.DrawArc($pen, [single]((TX $na.gx) - $rr), [single]((TY $na.gy) - $rr), [single](2 * $rr), [single](2 * $rr), [single]($d1 - 90), [single]$sw)
  } else { $gr.DrawLine($pen, (TX $na.x), (TY $na.y), (TX $nb.x), (TY $nb.y)) }
}
function NodeR($nd) { $b0 = switch ($nd.type) { 'keystone' { 13 } 'notable' { 10 } 'jewel' { 8 } default { 5 } }; if ($isZoom) { $b0 * 1.9 } else { $b0 } }
function Draw-Node($nd, $cc, [bool]$hollow = $false) {
  $r0 = NodeR $nd; $x0 = TX $nd.x; $y0 = TY $nd.y
  if ($hollow) { $gr.FillEllipse((Brush $COL.bg), $x0 - $r0, $y0 - $r0, 2 * $r0, 2 * $r0); $gr.DrawEllipse((PenOf $cc 2.5), $x0 - $r0, $y0 - $r0, 2 * $r0, 2 * $r0) }
  else { $gr.FillEllipse((Brush $cc), $x0 - $r0, $y0 - $r0, 2 * $r0, 2 * $r0) }
}
function NodeColor([int]$nid) {
  if ($setWs1.Contains($nid)) { return $COL.ws1 }; if ($setWs2.Contains($nid)) { return $COL.ws2 }; if ($setMain.Contains($nid)) { return $COL.gold }
  if ($planNode.ContainsKey($nid)) { if ($steps[$planNode[$nid] - 1].phase -eq 'A') { return $COL.A } else { return $COL.B } }
  return $null
}
# 1) 背景
$penDim = PenOf $COL.dimL 1.6
foreach ($e in $edges) { if ((InView $nodes[$e[0]]) -and (InView $nodes[$e[1]])) { Draw-Edge $e[0] $e[1] $penDim } }
foreach ($nd in $nodes.Values) { if (InView $nd) { $r0 = [math]::Max(3, (NodeR $nd) - 3); $gr.FillEllipse((Brush $COL.dimN), (TX $nd.x) - $r0, (TY $nd.y) - $r0, 2 * $r0, 2 * $r0) } }
# 2) 武器组以后的路（虚线）
foreach ($e in $edges) {
  $ea = $e[0]; $eb = $e[1]; $fa = $wsFuture.ContainsKey($ea); $fb = $wsFuture.ContainsKey($eb)
  if (($fa -or $fb) -and ((NodeColor $ea) -or $fa) -and ((NodeColor $eb) -or $fb)) {
    $wsSet = if ($fa) { $wsFuture[$ea] } else { $wsFuture[$eb] }
    Draw-Edge $ea $eb (PenOf $(if ($wsSet -eq 1) { $COL.ws1 } else { $COL.ws2 }) 3.5 $true)
  }
}
# 3) 已点 + 规划的连线
foreach ($e in $edges) {
  $ea = $e[0]; $eb = $e[1]; $ca = NodeColor $ea; $cb = NodeColor $eb
  if (-not $ca -or -not $cb -or $nodes[$ea].asc -or $nodes[$eb].asc) { continue }
  $pa = $planNode.ContainsKey($ea); $pb = $planNode.ContainsKey($eb)
  if ($pa -or $pb) { Draw-Edge $ea $eb (PenOf $(if ($pa) { $ca } else { $cb }) 6); continue }
  $cc = $COL.gold; if ($setWs1.Contains($ea) -or $setWs1.Contains($eb)) { $cc = $COL.ws1 }; if ($setWs2.Contains($ea) -or $setWs2.Contains($eb)) { $cc = $COL.ws2 }
  Draw-Edge $ea $eb (PenOf $cc 4)
}
# 4) 节点
foreach ($nid in $wsFuture.Keys) { Draw-Node $nodes[$nid] $(if ($wsFuture[$nid] -eq 1) { $COL.ws1 } else { $COL.ws2 }) $true }
foreach ($nid in @($setMain) + @($spec.ws1) + @($spec.ws2) + @($planNode.Keys)) { $cc = NodeColor $nid; if ($cc -and -not $nodes[$nid].asc) { Draw-Node $nodes[$nid] $cc } }
# 5) 放大图：标出不点的大点名字、规划小点名字
if ($isZoom) {
  foreach ($nid in $planNode.Keys) { $nd = $nodes[$nid]; if ((InView $nd) -and $nd.type -eq 'small') { $nw = $gr.MeasureString($nd.name, $fontS).Width; $gr.DrawString($nd.name, $fontS, (Brush $COL.A), ((TX $nd.x) - $nw / 2), ((TY $nd.y) + 14)) } }
  $wsIds = @($wsTargets | ForEach-Object { $_.id })
  foreach ($nd in $nodes.Values) { if ((InView $nd) -and ($nd.type -in 'notable', 'keystone') -and -not $planNode.ContainsKey($nd.id) -and ($wsIds -notcontains $nd.id) -and $nd.id -ne $MarkBad) { $nw = $gr.MeasureString($nd.name, $fontS).Width; $gr.DrawString($nd.name, $fontS, (Brush $COL.sub), ((TX $nd.x) - $nw / 2), ((TY $nd.y) + 12)) } }
}
# 6) 标签（自动避让）
$placed = New-Object System.Collections.Generic.List[System.Drawing.RectangleF]
$placed.Add((New-Object Drawing.RectangleF(0, 0, $mainW, ($top - 4))))
$labelItems = New-Object System.Collections.Generic.List[object]
foreach ($st in $steps) { $labelItems.Add(@{ nd = $nodes[$st.id]; l1 = ('{0}  ({1}点)' -f $st.name, $st.cost); l2 = $st.zh; tint = $(if ($st.phase -eq 'A') { $COL.A } else { $COL.B }); badge = "$($st.k)" }) }
foreach ($t in $wsTargets) { $labelItems.Add(@{ nd = $nodes[$t.id]; l1 = ('武器组{0}：{1}' -f $(if ($t.ws -eq 1) { 'I' } else { 'II' }), $t.name); l2 = ('以后再点 · ' + $t.zh); tint = $(if ($t.ws -eq 1) { $COL.ws1 } else { $COL.ws2 }); badge = '' }) }
if ($MarkBad) { $labelItems.Add(@{ nd = $nodes[$MarkBad]; l1 = $MarkBadText1; l2 = $MarkBadText2; tint = $COL.red; badge = 'X' }) }
foreach ($li in $labelItems) { $x0 = TX $li.nd.x; $y0 = TY $li.nd.y; $placed.Add((New-Object Drawing.RectangleF(($x0 - 13), ($y0 - 13), 26, 26))) }
if ($startNode -and -not $isZoom) { $x0 = TX $startNode.x; $y0 = TY $startNode.y; $placed.Add((New-Object Drawing.RectangleF(($x0 - 20), ($y0 - 20), 200, 40))) }
if ($isZoom) { foreach ($nid in $planNode.Keys) { $nd = $nodes[$nid]; if ((InView $nd) -and $nd.type -eq 'small') { $nw = $gr.MeasureString($nd.name, $fontS).Width; $placed.Add((New-Object Drawing.RectangleF(((TX $nd.x) - $nw / 2), ((TY $nd.y) + 12), $nw, 22))) } } }
function Overlaps($rect) { foreach ($q in $placed) { if ($q.IntersectsWith($rect)) { return $true } }; return $false }
foreach ($li in $labelItems) {
  if (-not (InView $li.nd)) { continue }
  $x0 = TX $li.nd.x; $y0 = TY $li.nd.y
  $bw = [math]::Max($gr.MeasureString($li.l1, $fontL).Width, $gr.MeasureString($li.l2, $fontS).Width) + 16; if ($li.badge) { $bw += 36 }; $bh = 48
  $cands = @()
  foreach ($d in 20, 60, 110, 170, 240) {
    $cands += , @(($x0 + $d), ($y0 - $bh / 2)); $cands += , @(($x0 - $d - $bw), ($y0 - $bh / 2))
    $cands += , @(($x0 - $bw / 2), ($y0 - $d - $bh)); $cands += , @(($x0 - $bw / 2), ($y0 + $d))
    $cands += , @(($x0 + $d), ($y0 - $d - $bh / 2)); $cands += , @(($x0 + $d), ($y0 + $d - $bh / 2))
    $cands += , @(($x0 - $d - $bw), ($y0 - $d - $bh / 2)); $cands += , @(($x0 - $d - $bw), ($y0 + $d - $bh / 2))
  }
  $choice = $null
  foreach ($cd in $cands) {
    $rc = New-Object Drawing.RectangleF([single]$cd[0], [single]$cd[1], [single]$bw, [single]$bh)
    if ($rc.X -lt 4 -or $rc.Right -gt ($mainW - 4) -or $rc.Y -lt $top -or $rc.Bottom -gt ($imgH - 4)) { continue }
    if (-not (Overlaps (New-Object Drawing.RectangleF(($rc.X - 8), ($rc.Y - 8), ($rc.Width + 16), ($rc.Height + 16))))) { $choice = $rc; break }
  }
  if (-not $choice) { $choice = New-Object Drawing.RectangleF(($x0 + 20), ($y0 - 24), $bw, $bh) }
  $placed.Add($choice)
  $cx = [math]::Max($choice.X, [math]::Min($x0, $choice.Right)); $cy = [math]::Max($choice.Y, [math]::Min($y0, $choice.Bottom))
  if ([math]::Abs($cx - $x0) + [math]::Abs($cy - $y0) -gt 26) { $gr.DrawLine((PenOf $li.tint 2), $x0, $y0, [single]$cx, [single]$cy) }
  $gr.FillRectangle((Brush $COL.box), $choice)
  $gr.DrawRectangle((PenOf $li.tint 1.5), $choice.X, $choice.Y, $choice.Width, $choice.Height)
  $tx0 = $choice.X + 7
  if ($li.badge) {
    $gr.FillEllipse((Brush $li.tint), $tx0, ($choice.Y + 9), 30, 30)
    $sf = New-Object Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
    $gr.DrawString($li.badge, $(if ($li.badge.Length -gt 1) { $fontN2 } else { $fontN }), (Brush $COL.bg), (New-Object Drawing.RectangleF($tx0, ($choice.Y + 9), 30, 30)), $sf)
    $tx0 += 38
  }
  $gr.DrawString($li.l1, $fontL, (Brush $li.tint), $tx0, ($choice.Y + 3))
  $gr.DrawString($li.l2, $fontS, (Brush $COL.text), $tx0, ($choice.Y + 25))
}
if ($startNode -and -not $isZoom) { $x0 = TX $startNode.x; $y0 = TY $startNode.y; $gr.DrawEllipse((PenOf $COL.text 3), $x0 - 18, $y0 - 18, 36, 36); $gr.FillRectangle((Brush $COL.box), $x0 + 22, $y0 - 14, 150, 30); $gr.DrawString('起点（' + $spec.class + '）', $fontL, (Brush $COL.text), $x0 + 26, $y0 - 12) }
# 7) 标题和图例
$t1 = if ($Title1) { $Title1 } else { $cfg.title + '：主天赋只加不洗，按编号往下加' }
$t2 = if ($Title2) { $Title2 } else { '按 {0} 的 {1} 级天赋画（存档时间 {2:MM-dd HH:mm}）；之后在游戏里多点的点不在图上。位置和游戏里一致。' -f (Split-Path $buildFile -Leaf), $spec.level, (Get-Item $buildFile).LastWriteTime }
$gr.DrawString($t1, $fontT, (Brush $COL.text), 20, 14)
$gr.DrawString($t2, $fontS, (Brush $COL.sub), 22, 52)
$nA = @($steps | Where-Object { $_.phase -eq 'A' }).Count
$legend = @(, @($COL.gold, '已点主天赋', $false))
foreach ($num in 1,2) {
  if ($spec."ws$num") { $legend += , @($COL."ws$num", "已点武器组 $num", $false) }
}
$legend += , @($COL.A, $cfg.phases.A, $false)
if ($steps.Count -gt $nA) { $legend += , @($COL.B, $cfg.phases.B, $false) }
if ($wsTargets) { $legend += , @($COL.sub, '虚线为武器组后续路线', $true) }
$lx = 22; $ly = 78
foreach ($it in $legend) {
  if ($it[2]) { $gr.DrawLine((PenOf $it[0] 3 $true), $lx, $ly + 10, $lx + 26, $ly + 10) } else { $gr.FillEllipse((Brush $it[0]), $lx + 6, $ly + 2, 16, 16) }
  $gr.DrawString($it[1], $fontS, (Brush $COL.text), $lx + 32, $ly); $lx += $gr.MeasureString($it[1], $fontS).Width + 52
}
# 8) 右侧面板（全图才有）
if (-not $isZoom) {
  $px = $mainW + 30; $py = $top
  $gr.FillRectangle((Brush ([Drawing.Color]::FromArgb(20, 26, 36))), $mainW + 10, $top - 10, $panelW - 20, $imgH - $top)
  $gr.DrawString('加点顺序', $fontH, (Brush $COL.text), $px, $py); $py += 36
  $lastPhase = ''
  foreach ($st in $steps) {
    if ($st.phase -ne $lastPhase) { if ($lastPhase) { $py += 10 }; $gr.DrawString($cfg.phases."$($st.phase)", $fontL, (Brush $(if ($st.phase -eq 'A') { $COL.A } else { $COL.B })), $px, $py); $py += 28; $lastPhase = $st.phase }
    $tint = if ($st.phase -eq 'A') { $COL.A } else { $COL.B }
    $gr.FillEllipse((Brush $tint), $px, $py + 1, 28, 28)
    $sf = New-Object Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
    $gr.DrawString("$($st.k)", $(if ($st.k -ge 10) { $fontN2 } else { $fontN }), (Brush $COL.bg), (New-Object Drawing.RectangleF($px, ($py + 1), 28, 28)), $sf)
    $gr.DrawString(('{0}  {1}点' -f $st.name, $st.cost), $fontL, (Brush $COL.text), $px + 38, $py)
    $gr.DrawString(('累计 {0} 点' -f $st.cum), $fontS, (Brush $COL.sub), $px + 700, $py + 2)
    $gr.DrawString($st.zh, $fontS, (Brush $COL.sub), $px + 38, $py + 22); $py += 50
  }
  $py += 6
  if ($wsTargets) {
    $gr.DrawString('武器组（武器组点数增加后再点）', $fontL, (Brush $COL.text), $px, $py); $py += 28
    foreach ($wsn in 1, 2) {
      $ts = @($wsTargets | Where-Object { $_.ws -eq $wsn }); if (-not $ts) { continue }
      $gr.DrawString(('{0} {1}组：{2}（共 {3} 点）' -f $(if ($wsn -eq 1) { 'I' } else { 'II' }), $cfg.wsNames."$wsn", (($ts | ForEach-Object { $_.name }) -join ' → '), $wsCost[$wsn]), $fontS, (Brush $(if ($wsn -eq 1) { $COL.ws1 } else { $COL.ws2 })), $px, $py); $py += 24
    }
    $py += 16
  }
  if ($ascCfg -and $ascAll) {
    $gr.DrawString('升华：建议调整的地方（可选，洗点花金币）', $fontH, (Brush $COL.text), $px, $py); $py += 34
    $ax = $ascAll | ForEach-Object { $_.x }; $ay = $ascAll | ForEach-Object { $_.y }
    $aMinX = ($ax | Measure-Object -Minimum).Minimum; $aMaxX = ($ax | Measure-Object -Maximum).Maximum
    $aMinY = ($ay | Measure-Object -Minimum).Minimum; $aMaxY = ($ay | Measure-Object -Maximum).Maximum
    $boxH = 430
    $ascS = [math]::Min(($panelW - 80 - 220) / ($aMaxX - $aMinX), ($boxH - 80) / ($aMaxY - $aMinY))
    $aox = $px + 110; $aoy = $py + 40
    $ascIds = New-IntSet ($ascAll | ForEach-Object { $_.id })
    foreach ($e in $edges) {
      if (-not ($ascIds.Contains($e[0]) -and $ascIds.Contains($e[1]))) { continue }
      $ea = $e[0]; $eb = $e[1]; $pen = PenOf $COL.dimL 2
      if ($setAsc.Contains($ea) -and $setAsc.Contains($eb)) { $pen = PenOf $COL.gold 4 }
      if ((($ascRemove -contains $ea) -or ($ascRemove -contains $eb)) -and $setAsc.Contains($ea) -and $setAsc.Contains($eb)) { $pen = PenOf $COL.red 4 }
      if (($ascAlt.ContainsKey($ea) -or $ascAlt.ContainsKey($eb)) -and ($ascKeep.Contains($ea) -or $ascAlt.ContainsKey($ea)) -and ($ascKeep.Contains($eb) -or $ascAlt.ContainsKey($eb))) { $pen = PenOf $COL.A 4 $true }
      $gr.DrawLine($pen, [single]($aox + ($nodes[$ea].x - $aMinX) * $ascS), [single]($aoy + ($nodes[$ea].y - $aMinY) * $ascS), [single]($aox + ($nodes[$eb].x - $aMinX) * $ascS), [single]($aoy + ($nodes[$eb].y - $aMinY) * $ascS))
    }
    foreach ($nd in $ascAll) {
      $isBig = $nd.type -eq 'notable' -or $ascCfg.alternatives -contains $nd.id
      $r0 = if ($isBig) { 11 } else { 6 }
      $x0 = [single]($aox + ($nd.x - $aMinX) * $ascS); $y0 = [single]($aoy + ($nd.y - $aMinY) * $ascS)
      $cc = $COL.dimN; $hol = $false
      if ($setAsc.Contains($nd.id)) { $cc = $COL.gold }
      if ($ascRemove -contains $nd.id) { $cc = $COL.red }
      if ($ascAlt.ContainsKey($nd.id)) { $cc = $COL.A; $hol = $true }
      if ($hol) { $gr.FillEllipse((Brush $COL.bg), $x0 - $r0, $y0 - $r0, 2 * $r0, 2 * $r0); $gr.DrawEllipse((PenOf $cc 3), $x0 - $r0, $y0 - $r0, 2 * $r0, 2 * $r0) } else { $gr.FillEllipse((Brush $cc), $x0 - $r0, $y0 - $r0, 2 * $r0, 2 * $r0) }
      if ($ascRemove -contains $nd.id) { $pn = PenOf $COL.text 2.5; $gr.DrawLine($pn, $x0 - 6, $y0 - 6, $x0 + 6, $y0 + 6); $gr.DrawLine($pn, $x0 - 6, $y0 + 6, $x0 + 6, $y0 - 6) }
      $lab = $null; $lc = $COL.text
      if ($ascRemove -contains $nd.id) { $lab = $(if ($isBig) { $nd.name + ' ✕ 洗掉' } else { '✕ 洗掉' }); $lc = $COL.red }
      elseif ($ascCfg.alternatives -contains $nd.id) { $lab = $nd.name + '（二选一）'; $lc = $COL.A }
      elseif ($setAsc.Contains($nd.id) -and $isBig) { $lab = $nd.name + ' ✓'; $lc = $COL.gold }
      if ($lab) { $gr.DrawString($lab, $fontS, (Brush $lc), $x0 + 13, $y0 - 9) }
    }
    $py = $aoy + $boxH - 20
    $gr.DrawString('金色 = 保留    红色 ✕ = 洗掉    蓝色虚线 = 改点到这里（二选一）', $fontS, (Brush $COL.sub), $px, $py); $py += 24
    if ($ascCfg.zh) { $gr.DrawString($ascCfg.zh, $fontS, (Brush $COL.sub), $px, $py); $py += 40 }
  }
  if ($cfg.source) { $gr.DrawString($cfg.source, $fontS, (Brush $COL.sub), $px, $py) }
}
$bmp.Save($OutPng, [Drawing.Imaging.ImageFormat]::Png)
$gr.Dispose(); $bmp.Dispose()
"saved $OutPng  ${imgW}x${imgH}"
