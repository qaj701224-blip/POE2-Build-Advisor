# poe2-lib.ps1 —— POE2 助手共用函数库（Windows PowerShell 5.1）
# 用法：在其他脚本开头写  . "$PSScriptRoot\poe2-lib.ps1"
#
# PS 5.1 踩坑（写新脚本前必读）：
#   1. 变量名不区分大小写：$c 会覆盖 $C，$n 会覆盖参数 $N，$plan 会覆盖参数 $Plan。函数内局部变量也会覆盖同名参数。
#   2. $pid / $PID 是只读系统变量，不能当循环变量。
#   3. 含中文的 .ps1 必须存成 "UTF-8 带 BOM"，否则中文会被按 GBK 读成乱码。中文路径尽量用参数从命令行传入。
#   4. ConvertTo-Json 要用 -InputObject（不要用管道），否则单元素数组会被拆开。

$ErrorActionPreference = 'Stop'
$Poe2Inv = [Globalization.CultureInfo]::InvariantCulture

# ---------------------------------------------------------------- 配置 ----
# 读工具包根目录的 config.json（模板见 config.example.json）；没填的项自动识别。
$Poe2Root = Split-Path $PSScriptRoot -Parent
$Poe2ConfigFile = Join-Path $Poe2Root 'config.json'
$Poe2Cfg = if (Test-Path -LiteralPath $Poe2ConfigFile) { [IO.File]::ReadAllText($Poe2ConfigFile, [Text.Encoding]::UTF8) | ConvertFrom-Json } else { $null }
function Get-Poe2CfgValue([string]$Name, $Default = $null) { if ($Poe2Cfg -and $Poe2Cfg.PSObject.Properties[$Name] -and "$($Poe2Cfg.$Name)") { return $Poe2Cfg.$Name }; return $Default }

# 找 PoB (PoE2) 安装目录：config.json → 正在运行的 PoB → 开始菜单/桌面快捷方式 → 常见目录
function Find-Poe2PobDir {
  $c = Get-Poe2CfgValue 'pobDir'; if ($c -and (Test-Path (Join-Path $c 'TreeData'))) { return $c }
  $proc = Get-Process -Name 'Path of Building-PoE2' -ErrorAction SilentlyContinue | Where-Object { $_.Path } | Select-Object -First 1
  if ($proc) { return (Split-Path $proc.Path -Parent) }
  try {
    $sh = New-Object -ComObject WScript.Shell
    $lnkDirs = @("$env:APPDATA\Microsoft\Windows\Start Menu\Programs", "$env:ProgramData\Microsoft\Windows\Start Menu\Programs", [Environment]::GetFolderPath('Desktop'), "$env:PUBLIC\Desktop")
    foreach ($d in $lnkDirs) {
      if (-not (Test-Path $d)) { continue }
      foreach ($l in Get-ChildItem $d -Recurse -Filter *.lnk -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Path of Building' -and $_.Name -match 'PoE2|PoE 2' }) {
        $tp = $sh.CreateShortcut($l.FullName).TargetPath
        if ($tp -and (Test-Path (Join-Path (Split-Path $tp -Parent) 'TreeData'))) { return (Split-Path $tp -Parent) }
      }
    }
  } catch { }
  foreach ($d in @("$env:APPDATA\Path of Building Community (PoE2)", "$env:LOCALAPPDATA\Programs\Path of Building Community (PoE2)", "$env:ProgramFiles\Path of Building Community (PoE2)", "${env:ProgramFiles(x86)}\Path of Building Community (PoE2)", "$env:ProgramData\Path of Building Community (PoE2)")) {
    if ($d -and (Test-Path (Join-Path $d 'TreeData'))) { return $d }
  }
  return $null
}
$Poe2PobDir = Find-Poe2PobDir
$documentsRoot = [Environment]::GetFolderPath('MyDocuments')
if (!$documentsRoot) { $documentsRoot = Join-Path $HOME 'Documents' }
$defaultBuilds = Join-Path $documentsRoot 'Path of Building (PoE2)\Builds'
if ($Poe2PobDir -and !(Test-Path -LiteralPath (Join-Path $Poe2PobDir 'installed.cfg')) -and
    (Test-Path -LiteralPath (Join-Path $Poe2PobDir 'Builds'))) {
  $defaultBuilds = Join-Path $Poe2PobDir 'Builds'
}
$Poe2 = @{
  Root      = $Poe2Root
  PobDir    = $Poe2PobDir
  BuildsDir = (Get-Poe2CfgValue 'buildsDir' $defaultBuilds)
  ToolsDir  = $PSScriptRoot
  CacheDir  = (Join-Path $PSScriptRoot 'cache')
  League    = (Get-Poe2CfgValue 'league' '')
  ApiDump   = $(if ($Poe2PobDir) { Join-Path $Poe2PobDir 'poe_api_response.json' } else { $null })
  Ee2StatsUrl = 'https://raw.githubusercontent.com/Kvan7/Exiled-Exchange-2/master/renderer/public/data/en/stats.ndjson'
}
if (-not (Test-Path -LiteralPath $Poe2.CacheDir)) { [void][IO.Directory]::CreateDirectory($Poe2.CacheDir) }
function Assert-Poe2Pob { if (-not $Poe2.PobDir) { throw '找不到 Path of Building (PoE2) 安装目录。先运行 setup-check.ps1，或在 config.json 里填写 "pobDir"。' } }

function Get-Poe2Ascendancy($BuildElement) {
  $value = [string]$BuildElement.ascendClassName
  if ([string]::IsNullOrWhiteSpace($value)) { return 'None' }
  return $value
}

# 首次绑定和后续导入共用同一组检查。网页 XML 未必带角色标识。
function Test-Poe2ExportData($Root, [string]$Character, [switch]$RequireWeapon) {
  if (!$Root -or $Root.SelectNodes('Build').Count -ne 1 -or
      [string]::IsNullOrWhiteSpace($Root.Build.className)) { throw 'CLASS' }
  $level = [int]$Root.Build.level
  if ($level -lt 1 -or $level -gt 100) { throw 'LEVEL' }
  if ($Character -and $Root.Import.lastCharacterHash) {
    $sha = [Security.Cryptography.SHA1]::Create()
    try { $hex = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Character))).Replace('-', '') }
    finally { $sha.Dispose() }
    if ($hex -ne $Root.Import.lastCharacterHash) { throw 'IDENTITY' }
  }
  $items = Get-Poe2ActiveSet $Root.Items 'ItemSet' 'activeItemSet'
  $skills = Get-Poe2ActiveSet $Root.Skills 'SkillSet' 'activeSkillSet'
  if (!$items -or !$skills -or !$Root.Tree) { throw 'INCOMPLETE' }
  $tree = $Root.Tree.SelectNodes('Spec')[[Math]::Max(0, [int]$Root.Tree.activeSpec - 1)]
  $slots = @($items.SelectNodes("Slot[@itemId!='0']"))
  $groups = @($skills.SelectNodes("Skill[not(@removed='true') and not(@enabled='false') and Gem[not(@enabled='false')]]"))
  if (!$tree.nodes -or !$slots.Count -or !$groups.Count) { throw 'INCOMPLETE' }
  if ($RequireWeapon -and !$items.SelectSingleNode("Slot[starts-with(@name, 'Weapon ') and @itemId!='0']")) { throw 'INCOMPLETE' }
  foreach ($slot in $slots) {
    $id = $slot.itemId
    if ($id -notmatch '^\d+$' -or $Root.SelectNodes("Items/Item[@id='$id']").Count -ne 1) { throw 'SLOT' }
  }
  [pscustomobject]@{level=$level; slots=$slots.Count; groups=$groups.Count; nodes=@($tree.nodes -split ',').Count}
}

# 只看指定角色的 XML 与浏览器编号副本。
function Get-SolvedExileExport([switch]$All) {
  $cfg = Get-Poe2CfgValue 'solvedExile'
  if (!$cfg -or !$cfg.baseNames -or !$cfg.baseClass -or !$cfg.ascendancy) { return }
  $stem = ($cfg.baseNames | ForEach-Object { [regex]::Escape($_) }) -join '|'
  $candidates = foreach ($folder in $cfg.folders) {
    if (!(Test-Path -LiteralPath $folder -PathType Container)) { continue }
    Get-ChildItem -LiteralPath $folder -File -Filter '*.xml' |
      Where-Object { $_.BaseName -match "^(?:$stem)(?:\s*\(\d+\))?$" -and !($_.Attributes -band [IO.FileAttributes]::ReparsePoint) }
  }
  $approved = $null
  $checked = @()
  foreach ($file in ($candidates | Sort-Object LastWriteTimeUtc -Descending)) {
    try {
      if ($file.Length -gt 16MB -or !$file.Length) { throw '文件大小异常' }
      $x = (Read-Poe2Xml ([IO.File]::ReadAllText($file.FullName))).PathOfBuilding2
      if ($x.Build.className -ne $cfg.baseClass -or (Get-Poe2Ascendancy $x.Build) -ne $cfg.ascendancy) { throw '职业或升华不同' }
      $lv = [int]$x.Build.level
      if ($lv -lt [int]$cfg.minLevel -or $lv -gt 100) { throw '等级不匹配' }
      $null = Test-Poe2ExportData $x $cfg.bridge.character
    } catch { Write-Warning "跳过 $($file.Name)  $($_.Exception.Message)"; continue }
    if (!$approved) { $approved = [pscustomobject]@{ File=$file; Level=$lv } }
    elseif ($lv -gt $approved.Level) { throw '旧文件的等级更高，请核实网站是否重新导入了当前角色。' }
    if ($All) { $checked += $file }
  }
  if ($All) { return $checked }
  if ($approved) { return $approved.File }
}

# 多个存档时不根据修改时间猜角色。配置中的相对路径只在 Builds 内查找。
function Resolve-Poe2Build([string]$Name = '') {
  if (!$Name) {
    $export = Get-SolvedExileExport
    if ($export) { return $export.FullName }
    $Name = Get-Poe2CfgValue 'build' ''
    $se = Get-Poe2CfgValue 'solvedExile'
    if ($se -and $se.baseline -and (Test-Path -LiteralPath $se.baseline -PathType Leaf)) {
      $copy = Get-Item -LiteralPath $se.baseline
      $backup = if ($Name) { if ([IO.Path]::IsPathRooted($Name)) { $Name } else { Join-Path $Poe2.BuildsDir $Name } }
      $pobFile = if ($backup -and (Test-Path -LiteralPath $backup -PathType Leaf)) { Get-Item -LiteralPath $backup }
      if (!$pobFile -or $copy.LastWriteTimeUtc -ge $pobFile.LastWriteTimeUtc) {
        if (!$copy.Length -or $copy.Length -gt 16MB) { throw '已登记的基线文件大小异常。' }
        $checked = (Read-Poe2Xml ([IO.File]::ReadAllText($copy.FullName))).PathOfBuilding2.Build
        if ($checked.className -ne $se.baseClass -or (Get-Poe2Ascendancy $checked) -ne $se.ascendancy -or [int]$checked.level -lt [int]$se.minLevel) { throw '登记的基线角色与配置不一致。' }
        Write-Warning '下载目录缺少匹配导出，使用已核对的 Solved Exile 历史基线。当前实装可能已经改变。'
        return $copy.FullName
      }
    }
    if ($se -and $se.baseNames) { Write-Warning '没有匹配的 Solved Exile 导出，使用配置的 PoB 备份。' }
  }
  if ($Name) {
    $path = if ([IO.Path]::IsPathRooted($Name)) { $Name } else { Join-Path $Poe2.BuildsDir $Name }
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "找不到存档 $path，请确认已保存。" }
    return (Get-Item -LiteralPath $path).FullName
  }
  if (!$Poe2.BuildsDir -or !(Test-Path -LiteralPath $Poe2.BuildsDir -PathType Container)) { throw '没有可用的快照目录。请通过 -Build 指定 XML 绝对路径，或按 README 绑定角色。' }
  $files = @(Get-ChildItem -LiteralPath $Poe2.BuildsDir -Filter *.xml -File -Recurse -ErrorAction SilentlyContinue)
  if ($files.Count -ne 1) { throw "存档有 $($files.Count) 个，请指定 -Build 或配置 build（$($Poe2.BuildsDir)）。" }
  return $files[0].FullName
}

function Read-Poe2Xml([string]$Raw) {
  if (!$Raw -or $Raw.Length -gt 16MB) { throw '存档文件过大或为空。' }
  $doc = New-Object System.Xml.XmlDocument
  $doc.XmlResolver = $null
  if ($Raw -match '<!DOCTYPE') { throw 'PoB 存档不应含 DTD。' }
  $doc.LoadXml($Raw)
  if ($doc.DocumentElement.LocalName -ne 'PathOfBuilding2' -or !$doc.PathOfBuilding2.Build) { throw '需要 PoE2 存档，已拒绝 PoE1 或其他 XML。' }
  return $doc
}

# ---------------------------------------------------------------- 天赋树 ----
function Build-Poe2TreeCache([string]$TreeLua, [string]$CacheFile, [string]$Stamp) {
  $lua = [IO.File]::ReadAllText($TreeLua)
  $cs = $lua.IndexOf('orbitAnglesByOrbit={'); $ce = $lua.IndexOf('orbitRadii={', $cs)
  $angles = @{}
  foreach ($am in [regex]::Matches($lua.Substring($cs, $ce - $cs), '(?s)\[(\d+)\]=\{(.*?)\}')) {
    $vals = @{}
    foreach ($v in [regex]::Matches($am.Groups[2].Value, '\[(\d+)\]=([-\d\.eE]+)')) { $vals[[int]$v.Groups[1].Value] = [double]$v.Groups[2].Value }
    $angles[[int]$am.Groups[1].Value] = $vals
  }
  $radii = @{}
  foreach ($v in [regex]::Matches([regex]::Match($lua.Substring($ce), '(?s)orbitRadii=\{(.*?)\}').Groups[1].Value, '\[(\d+)\]=([-\d\.]+)')) { $radii[[int]$v.Groups[1].Value] = [double]$v.Groups[2].Value }
  $gs = $lua.IndexOf("`n`tgroups={"); $ge = $lua.IndexOf("`n`tjewelSlots={", $gs)
  $groupPos = @{}
  foreach ($gm in [regex]::Matches($lua.Substring($gs, $ge - $gs), '(?s)\n\t\t\[(\d+)\]=\{.*?\n\t\t\tx=([-\d\.eE]+),\s*\n\t\t\ty=([-\d\.eE]+)')) {
    $groupPos[[int]$gm.Groups[1].Value] = @([double]$gm.Groups[2].Value, [double]$gm.Groups[3].Value)
  }
  $ns = $lua.IndexOf("`n`tnodes={"); $nodeEnd = $lua.IndexOf("`n`tspriteCoords={", $ns)
  $sb = New-Object Text.StringBuilder
  [void]$sb.AppendLine("#stamp=$Stamp")
  [void]$sb.AppendLine('#id	name	type	asc	classes	onlyImage	group	orbit	angle	x	y	gx	gy	r	conn	stats')
  $rx = [regex]'(?m)^\t\t\[(\d+)\]=\{'
  $nm = $rx.Match($lua, $ns)
  while ($nm.Success -and $nm.Index -lt $nodeEnd) {
    $nid = [int]$nm.Groups[1].Value
    $end = $lua.IndexOf("`n`t`t}", $nm.Index)
    $blk = $lua.Substring($nm.Index, $end - $nm.Index)
    $g = [regex]::Match($blk, '\n\t\t\tgroup=(\d+)'); $o = [regex]::Match($blk, '\n\t\t\torbit=(\d+)'); $oi = [regex]::Match($blk, '\n\t\t\torbitIndex=(\d+)')
    $px = ''; $py = ''; $gx = ''; $gy = ''; $rr = ''; $ang = '0'; $grp = '-1'; $orbS = '-1'
    if ($g.Success) { $grp = $g.Groups[1].Value }
    if ($o.Success) { $orbS = $o.Groups[1].Value }
    if ($g.Success -and $o.Success -and $oi.Success -and $groupPos.ContainsKey([int]$grp)) {
      $gp = $groupPos[[int]$grp]; $orb = [int]$orbS
      $a = $angles[$orb + 1][[int]$oi.Groups[1].Value + 1]; $r = $radii[$orb + 1]
      $px = ($gp[0] + [math]::Sin($a) * $r).ToString('R', $Poe2Inv); $py = ($gp[1] - [math]::Cos($a) * $r).ToString('R', $Poe2Inv)
      $gx = $gp[0].ToString('R', $Poe2Inv); $gy = $gp[1].ToString('R', $Poe2Inv); $rr = $r.ToString('R', $Poe2Inv); $ang = $a.ToString('R', $Poe2Inv)
    }
    $type = 'small'
    if ($blk -match '\n\t\t\tisNotable=true') { $type = 'notable' }
    if ($blk -match '\n\t\t\tisKeystone=true') { $type = 'keystone' }
    if ($blk -match '\n\t\t\tisJewelSocket=true') { $type = 'jewel' }
    $name = [regex]::Match($blk, '\n\t\t\tname="([^"]*)"').Groups[1].Value
    $asc = [regex]::Match($blk, 'ascendancyName="([^"]*)"').Groups[1].Value
    $classes = ''
    $csm = [regex]::Match($blk, '(?s)classesStart=\{(.*?)\}')
    if ($csm.Success) { $classes = (([regex]::Matches($csm.Groups[1].Value, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) -join ',') ; if (-not $classes) { $classes = '?' } }
    $only = if ($blk -match 'isOnlyImage=true') { '1' } else { '0' }
    $conn = ([regex]::Matches($blk, 'id=(\d+),\s*\n\s*orbit') | ForEach-Object { $_.Groups[1].Value }) -join ','
    $sm = [regex]::Match($blk, '\n\t\t\tstats=\{(.*?)\n\t\t\t\}', 'Singleline').Groups[1].Value
    $stats = (([regex]::Matches($sm, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) -join ' / ') -replace '[\t\r\n]+', ' '
    [void]$sb.AppendLine(($nid, $name, $type, $asc, $classes, $only, $grp, $orbS, $ang, $px, $py, $gx, $gy, $rr, $conn, $stats) -join "`t")
    $nm = $nm.NextMatch()
  }
  [IO.File]::WriteAllText($CacheFile, $sb.ToString(), (New-Object Text.UTF8Encoding($false)))
}

# 返回 @{ nodes = id->节点; adj = id->相邻集合; edges = 边列表 }。第一次解析约 1 分钟，之后读缓存只要几秒。
function Get-Poe2Tree([string]$TreeVersion = '1_0') {
  Assert-Poe2Pob
  $treeLua = Join-Path $Poe2.PobDir "TreeData\$TreeVersion\tree.lua"
  $cacheFile = Join-Path $Poe2.CacheDir "tree-$TreeVersion.tsv"
  $stamp = [string](Get-Item -LiteralPath $treeLua).LastWriteTimeUtc.Ticks
  $fresh = (Test-Path $cacheFile) -and ((Get-Content -LiteralPath $cacheFile -TotalCount 1) -eq "#stamp=$stamp")
  if (-not $fresh) { Write-Host "parsing tree.lua ($TreeVersion) -> cache ..."; Build-Poe2TreeCache $treeLua $cacheFile $stamp }
  $treeNodes = @{}
  foreach ($line in [IO.File]::ReadLines($cacheFile, [Text.Encoding]::UTF8)) {
    if ($line.StartsWith('#')) { continue }
    $f = $line.Split("`t")
    $hasPos = [bool]$f[9]
    $treeNodes[[int]$f[0]] = [pscustomobject]@{
      id = [int]$f[0]; name = $f[1]; type = $f[2]; asc = $f[3]; classes = $f[4]; classStart = [bool]$f[4]; onlyImage = ($f[5] -eq '1')
      group = [int]$f[6]; orbit = [int]$f[7]; angle = [double]$f[8]
      x = $(if ($hasPos) { [double]$f[9] } else { $null }); y = $(if ($hasPos) { [double]$f[10] } else { $null })
      gx = $(if ($hasPos) { [double]$f[11] } else { $null }); gy = $(if ($hasPos) { [double]$f[12] } else { $null }); r = $(if ($hasPos) { [double]$f[13] } else { 0 })
      conn = @($f[14].Split(',', [StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { [int]$_ }); stats = $f[15]
    }
  }
  $adjacency = @{}
  foreach ($tn in $treeNodes.Values) { $adjacency[$tn.id] = New-Object System.Collections.Generic.HashSet[int] }
  $edgeList = New-Object System.Collections.Generic.List[object]
  foreach ($tn in $treeNodes.Values) { foreach ($c2 in $tn.conn) { if ($treeNodes.ContainsKey($c2)) { if ($adjacency[$tn.id].Add($c2)) { [void]$adjacency[$c2].Add($tn.id); $edgeList.Add(@($tn.id, $c2)) } } } }
  return @{ nodes = $treeNodes; adj = $adjacency; edges = $edgeList }
}

function New-IntSet($Items) { $hs = New-Object System.Collections.Generic.HashSet[int]; foreach ($i in $Items) { [void]$hs.Add([int]$i) }; return ,$hs }

# 广度优先找最短路径（返回需要新点的节点，不含起点）。
#   主天赋：不走升华点、职业起点、Blocked（一般传入武器组已点的点，主天赋不能借武器组的点连通）。
#   -Ascendancy 'Assassin'：只在该升华内部找。
function Find-Poe2Path($Tree, $Seeds, $Blocked, [int]$Target, [string]$Ascendancy = '') {
  $dist = @{}; $prev = @{}; $q = New-Object System.Collections.Generic.Queue[int]
  foreach ($s in $Seeds) { $dist[[int]$s] = 0; $q.Enqueue([int]$s) }
  while ($q.Count) {
    $u = $q.Dequeue()
    foreach ($v in $Tree.adj[$u]) {
      if ($dist.ContainsKey($v)) { continue }
      if ($Blocked -and $Blocked.Contains($v)) { continue }
      $nv = $Tree.nodes[$v]
      if ($Ascendancy) { if ($nv.asc -ne $Ascendancy) { continue } }
      elseif ($nv.asc -or $nv.classStart -or $nv.x -eq $null) { continue }
      $dist[$v] = $dist[$u] + 1; $prev[$v] = $u; $q.Enqueue($v)
    }
  }
  if (-not $dist.ContainsKey($Target)) { throw "cannot reach node $Target ($($Tree.nodes[$Target].name))" }
  $path = @(); $cur = $Target; while ($dist[$cur] -gt 0) { $path = ,$cur + $path; $cur = $prev[$cur] }
  return ,$path
}

# ------------------------------------------------------------- PoB 存档 ----
# 读 PoB 存档里的一棵天赋树（默认当前激活的那棵）。返回 all / ws1 / ws2 / level / class / ascendancy / title / specXml。
function Get-PobSpec([string]$BuildPath, [int]$SpecIndex = 0) {
  $raw = [IO.File]::ReadAllText($BuildPath, [Text.Encoding]::UTF8)
  $doc = Read-Poe2Xml $raw
  $treeEl = $doc.PathOfBuilding2.Tree
  $specEls = @($treeEl.Spec)
  if ($SpecIndex -le 0) { $SpecIndex = [int]$treeEl.activeSpec; if ($SpecIndex -le 0) { $SpecIndex = 1 } }
  $sp = $specEls[$SpecIndex - 1]
  $ids = { param($s) @(([string]$s).Split(',', [StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { [int]$_ }) }
  $w1 = $sp.SelectSingleNode('WeaponSet1'); $w2 = $sp.SelectSingleNode('WeaponSet2')
  $w3 = $sp.SelectSingleNode('WeaponSet3')
  if ($sp.treeVersion -and $sp.treeVersion -ne '1_0') { throw "存档天赋树版本 $($sp.treeVersion) 与规划器 1_0 不符，请先在 PoB 更新。" }
  [pscustomobject]@{
    all = & $ids $sp.nodes
    ws1 = $(if ($w1) { & $ids $w1.nodes } else { @() })
    ws2 = $(if ($w2) { & $ids $w2.nodes } else { @() })
    level = [int]$doc.PathOfBuilding2.Build.level
    class = $doc.PathOfBuilding2.Build.className
    ascendancy = $doc.PathOfBuilding2.Build.ascendClassName
    title = $sp.title
    specXml = $sp.OuterXml
    ws3 = $(if ($w3) { & $ids $w3.nodes } else { @() })
    rawXml = $raw
  }
}

# 把一棵树分成 主天赋 / 武器组1 / 武器组2 / 升华 四个集合
function Split-PobSpec($Tree, $Spec) {
  $w1 = New-IntSet $Spec.ws1; $w2 = New-IntSet $Spec.ws2
  if ($Spec.ws3) { throw '此天赋规划器只支持两组武器。已停止规划，避免把第三组专用点当成通用点。角色报告仍可用。' }
  $main = New-Object System.Collections.Generic.HashSet[int]; $ascSet = New-Object System.Collections.Generic.HashSet[int]
  foreach ($i in $Spec.all) {
    if (-not $Tree.nodes.ContainsKey($i)) { continue }
    if ($Tree.nodes[$i].asc) { [void]$ascSet.Add($i) } elseif (-not $w1.Contains($i) -and -not $w2.Contains($i)) { [void]$main.Add($i) }
  }
  @{ main = $main; ws1 = $w1; ws2 = $w2; asc = $ascSet }
}

# ------------------------------------------------------------- 市集链接 ----
# 市集网址末尾那串 = 查询 JSON 经 gzip 压缩后再 base64url 编码（官方站会把它转成自己的格式，但能识别）。
function ConvertTo-Poe2TradeUrl([string]$QueryJson, [string]$League = $Poe2.League) {
  if (!$League -or $League -match '(^| )SSF( |$)|Solo Self.Found') { throw '请确认交易联赛，缺少联赛或 SSF 不生成交易链接。' }
  $bytes = [Text.Encoding]::UTF8.GetBytes($QueryJson); $ms = New-Object IO.MemoryStream
  $gz = New-Object IO.Compression.GZipStream($ms, [IO.Compression.CompressionMode]::Compress); $gz.Write($bytes, 0, $bytes.Length); $gz.Close()
  $token = [Convert]::ToBase64String($ms.ToArray()).TrimEnd('=').Replace('+', '-').Replace('/', '_')
  'https://www.pathofexile.com/trade2/search/poe2/' + [Uri]::EscapeDataString($League) + '/' + $token
}
function ConvertFrom-Poe2TradeUrl([string]$Url) {
  $token = ($Url.TrimEnd('/') -split '/')[-1]
  if (-not $token.StartsWith('H4sI')) { throw 'this URL holds a server-side search id, not an encoded query' }
  $b = $token.Replace('-', '+').Replace('_', '/'); $b += '=' * ((4 - $b.Length % 4) % 4)
  $ms = New-Object IO.MemoryStream(, [Convert]::FromBase64String($b))
  $gz = New-Object IO.Compression.GZipStream($ms, [IO.Compression.CompressionMode]::Decompress)
  (New-Object IO.StreamReader($gz, [Text.Encoding]::UTF8)).ReadToEnd()
}

# 词缀 -> 市集编号。数据来自开源工具 Exiled Exchange 2（GitHub 公开），缓存 7 天。
# 注意：直接访问 pathofexile.com 的 trade API 会被 auto mode 拦下（Unauthorized Access），不要绕过。
function Get-Poe2TradeStats([switch]$Refresh) {
  if ($script:Poe2StatIndex -and -not $Refresh) { return $script:Poe2StatIndex }
  $file = Join-Path $Poe2.CacheDir 'ee2-stats.ndjson'
  if ($Refresh -or -not (Test-Path $file) -or ((Get-Date) - (Get-Item $file).LastWriteTime).TotalDays -gt 7) {
    Write-Host 'downloading EE2 stats.ndjson ...'
    Invoke-WebRequest -UseBasicParsing -Uri $Poe2.Ee2StatsUrl -OutFile $file
  }
  $index = @{}
  foreach ($line in [IO.File]::ReadLines($file, [Text.Encoding]::UTF8)) {
    if (-not $line.Trim()) { continue }
    $o = $line | ConvertFrom-Json
    # 有些行是合并组：{"resolve":...,"stats":[{ref,trade},...]}，里面的条目也要收进来（例如 "#% increased Movement Speed"）
    $entries = if ($o.PSObject.Properties['stats'] -and -not $o.PSObject.Properties['ref']) { @($o.stats) } else { @($o) }
    foreach ($en in $entries) {
      if ($en.ref -and $en.trade -and $en.trade.ids) { $key = $en.ref.ToLowerInvariant(); if (-not $index.ContainsKey($key)) { $index[$key] = [pscustomobject]@{ ref = $en.ref; ids = $en.trade.ids } } }
    }
  }
  $script:Poe2StatIndex = $index
  return $index
}
# 例：Find-Poe2TradeStat '+# total to Intelligence'  -> pseudo.pseudo_total_intelligence
#     Find-Poe2TradeStat '# to maximum Life'        -> explicit.stat_3299347043
#     Find-Poe2TradeStat 'mana' -List                -> 列出所有包含 mana 的词缀
function Find-Poe2TradeStat([string]$Text, [string]$Kind = 'auto', [switch]$List) {
  $index = Get-Poe2TradeStats
  if ($List) { return $index.Values | Where-Object { $_.ref -like "*$Text*" } | ForEach-Object { '{0}  =>  {1}' -f $_.ref, (($_.ids.PSObject.Properties | ForEach-Object { $_.Value[0] }) -join ' | ') } }
  $hit = $index[$Text.ToLowerInvariant()]
  if (-not $hit) { throw "stat not found: '$Text'  (try: Find-Poe2TradeStat '<keyword>' -List)" }
  $props = $hit.ids.PSObject.Properties
  if ($Kind -ne 'auto') { $p = $props | Where-Object Name -eq $Kind | Select-Object -First 1; if (-not $p) { throw "stat '$Text' has no $Kind id" }; return $p.Value[0] }
  foreach ($k in 'pseudo', 'explicit', 'implicit') { $p = $props | Where-Object Name -eq $k | Select-Object -First 1; if ($p) { return $p.Value[0] } }
  return ($props | Select-Object -First 1).Value[0]
}

# ------------------------------------------------------------- 文本清理 ----
# 官方 API 的词缀带标记：[Resistances|Fire Resistance] -> Fire Resistance
function Format-Poe2Mod([string]$Text) { ($Text -replace '\[([^\]\|]+)\|([^\]]+)\]', '$2') -replace '\[([^\]]+)\]', '$1' }

function Get-Poe2ActiveSet($Parent, $Element, $Attribute) {
  if (!$Parent) { return }
  $id = $Parent.GetAttribute($Attribute)
  $sets = $Parent.SelectNodes($Element)
  if (!$sets.Count) { return $Parent }
  if (!$id) { return $sets[0] }
  foreach ($set in $sets) { if ($set.GetAttribute('id') -eq $id) { return $set } }
  throw "存档中不存在激活的 $Element $id。"
}
