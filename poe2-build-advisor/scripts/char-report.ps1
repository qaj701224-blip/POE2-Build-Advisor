<#
只读检查 PoB2 当前存档。-XmlOnly 忽略共享 API 缓存，-ApiOnly 用于尚未保存的导入。
-Details 展示完整装备词缀。-Act 1..6 或 7（终局）用于估计章节抗性。
#>
param([string]$Build = '', [string]$ApiDump = '', [switch]$XmlOnly, [switch]$ApiOnly,
      [switch]$Details, [ValidateRange(0,7)][int]$Act = 0)
. "$PSScriptRoot\poe2-lib.ps1"
if ($XmlOnly -and $ApiOnly) { throw '不能同时指定 -XmlOnly 和 -ApiOnly。' }
if (!$ApiDump) { $ApiDump = $Poe2.ApiDump }
$fromXml = $null
function Show-Poe2Date($File) {
  $f = Get-Item -LiteralPath $File
  '{0}  {1:yyyy-MM-dd HH:mm:ss}' -f $f.FullName,$f.LastWriteTime
  if ($f.LastWriteTime -lt (Get-Date).AddDays(-1)) { '注意：快照已超过 24 小时，换装或升级后应重新导入。' }
}
$ps = @{}
$weaponSet = 1
$ch = $null
if (!$ApiOnly) {
  $buildPath = Resolve-Poe2Build $Build
  if (($Poe2Cfg.solvedExile.folders -contains (Split-Path $buildPath -Parent)) -or $Poe2Cfg.solvedExile.baseline -eq $buildPath) {
    $XmlOnly = $true
    'Solved Exile 本地导出。时间表示文件写入时间，请核对网站最近一次角色导入。'
  }
  if ((Get-Item -LiteralPath $buildPath).Length -gt 16MB) { throw '存档文件过大。' }
  $doc = Read-Poe2Xml ([IO.File]::ReadAllText($buildPath))
  $root = $doc.PathOfBuilding2
  $b = $root.Build
  Show-Poe2Date $buildPath
  if ($Poe2Cfg.solvedExile.bridge.folder -and (Split-Path $buildPath -Parent) -eq $Poe2Cfg.solvedExile.bridge.folder) {
    $pageInfo = [IO.Path]::ChangeExtension($buildPath,'stats.json')
    if ((Test-Path -LiteralPath $pageInfo -PathType Leaf) -and (Get-Item -LiteralPath $pageInfo).Length -lt 64KB) {
      try {
        $data = [IO.File]::ReadAllText($pageInfo) | ConvertFrom-Json -ErrorAction Stop
        if ($data.source -ne 'Solved Exile' -or $data.character -ne $Poe2Cfg.solvedExile.bridge.character -or [int]$data.level -ne [int]$b.level -or $data.sha256 -ne (Get-FileHash -LiteralPath $buildPath -Algorithm SHA256).Hash) { throw '网页记录与 XML 不匹配' }
        $localTime = ([DateTimeOffset]$data.at).ToLocalTime()
        "网站重新导入完成  $($localTime.ToString('yyyy-MM-dd HH:mm:ss zzz'))  $($data.character)  时间为网页读取时刻。"
        if ($data.importNotice) { "网站导入提示（模拟面板可能不完整） $($data.importNotice)" }
        if ($data.partial22820) { '网站提示 22820 部族遗物奖励未计入，检查咒符槽和实际效果。' }
        $fields = [ordered]@{life='生命';mana='魔力';spirit='精魂';es='能量护盾';str='力';dex='敏';int='智';lifeRegen='生命秒回';manaRegen='魔力秒回';armour='护甲';evasion='闪避';fire='火抗';cold='冰抗';lightning='电抗';chaos='混沌抗'}
        $readings = foreach ($k in $fields.Keys) {
          $v = [string]$data.stats.$k
          if ($v -match '^[-+−\d.,%/]{1,32}$') { "$($fields[$k]) $v" }
        }
        if ($readings) { '网页模拟值（受配置影响，以游戏面板为准）  ' + ($readings -join '  ') }
      } catch { Write-Warning '网页附加记录未通过验证，只分析 XML。' }
    }
  }
  $activeItems = Get-Poe2ActiveSet $root.Items 'ItemSet' 'activeItemSet'
  if ($activeItems.weaponSet) { $weaponSet = [int]$activeItems.weaponSet }
  elseif ($activeItems.useSecondWeaponSet -eq 'true') { $weaponSet = 2 }
  elseif ($root.Items.weaponSet) { $weaponSet = [int]$root.Items.weaponSet }
  "角色  $($b.className) / $($b.ascendClassName) Lv$($b.level)  武器组 $weaponSet"
  $items = @{}
  foreach ($item in $root.SelectNodes('Items/Item')) { $items[$item.GetAttribute('id')] = $item.InnerText.Trim() }
  $equipped = @{}
  foreach ($slot in $activeItems.Slot) {
    if (!$slot -or $slot.itemId -eq '0') { continue }
    if ($slot.name -match '^Weapon ') {
      $ws = if ($slot.name -match 'Swap') { 2 } elseif ($slot.name -match 'Set 3') { 3 } else { 1 }
      if ($ws -ne $weaponSet) { continue }
    }
    $equipped[$slot.name] = $items[$slot.itemId]
  }
  foreach ($stat in $b.SelectNodes('PlayerStat')) { $ps[$stat.stat] = $stat.value }
  if (!$ps.Count) { '该 XML 未含 PlayerStat，未提供的面板值不能按零计算。' }
  if ($ps.Count) {
    foreach ($keys in @('Life LifeUnreserved EnergyShield Armour Evasion BlockChance TotalEHP','Mana ManaUnreserved Spirit SpiritUnreserved LifeRegenRecovery ManaRegenRecovery ManaCost ManaCostPerSecond','Str ReqStr Dex ReqDex Int ReqInt','FireResist ColdResist LightningResist ChaosResist')) {
      ($keys.Split(' ') | Where-Object { $ps.ContainsKey($_) } | ForEach-Object { "$_=$($ps[$_])" }) -join '  '
    }
    $config = Get-Poe2ActiveSet $root.Config 'ConfigSet' 'activeConfigSet'
    $pen = -60
    if ($config) {
      $inputPen = $config.SelectSingleNode("Input[@name='resistancePenalty']")
      if ($inputPen -and $inputPen.number -ne $null) { $pen = [int]$inputPen.number }
    }
    "PoB 元素抗性惩罚 $pen%（未指定按 0.25.0 默认值）。游戏面板优先；消耗仅对应 PoB 所选技能。"
    if ($Act) {
      $delta = -10 * ($Act - 1) - $pen
      $est = foreach ($e in 'Fire','Cold','Lightning') {
        if (!$ps.ContainsKey($e+'Resist')) { continue }
        $raw = [double]$ps[$e+'Resist']
        $cap = if ($ps.ContainsKey($e+'ResistMax')) { [double]$ps[$e+'ResistMax'] } else { 75 }
        if ($raw -ge $cap -and $delta -lt 0) { "$e=已封顶，溢出未知" } else { "$e=$([math]::Min([double]$cap, [double]($raw+$delta)))%" }
      }
      "仅按章节修正估算（默认上限 75%，不含导入偏差） $($est -join ' ')"
    }
  }
}
if (!$XmlOnly -and $ApiDump -and (Test-Path -LiteralPath $ApiDump -PathType Leaf)) {
  try { $ch = ([IO.File]::ReadAllText((Get-Item -LiteralPath $ApiDump).FullName) | ConvertFrom-Json -ErrorAction Stop).character }
  catch { Write-Warning '角色导出不可解析，请等 PoB 完成导入。' }
  if (!$ch.name -or !$ch.level -or !$ch.PSObject.Properties['equipment']) { $ch = $null }
}
if ($ch -and !$ApiOnly) {
  $sha = [Security.Cryptography.SHA1]::Create()
  try { $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($ch.name))).Replace('-','') }
  finally { $sha.Dispose() }
  $mismatch = @()
  $omitted = @()
  if ($root.Import.lastCharacterHash -ne $hash) { $mismatch += '角色标识不同或缺失' }
  if ([int]$b.level -ne [int]$ch.level) { $mismatch += '等级不同' }
  if ($root.Import.lastLeague -and $root.Import.lastLeague -ne $ch.league -and $root.Import.lastLeague -notmatch '^All') { $mismatch += '联赛不同' }
  if ((Get-Item -LiteralPath $ApiDump).LastWriteTimeUtc -gt (Get-Item -LiteralPath $buildPath).LastWriteTimeUtc.AddSeconds(2)) { $mismatch += '重新导入后尚未保存' }
  $slotMap = @{Helm='Helmet'; BodyArmour='Body Armour'; Ring='Ring 1'; Ring2='Ring 2'; Ring3='Ring 3'; Amulet='Amulet'; Belt='Belt'; Gloves='Gloves'; Boots='Boots'; Weapon='Weapon 1'; Offhand='Weapon 2'; Weapon2='Weapon 1 Swap'; Offhand2='Weapon 2 Swap'; Weapon3='Weapon 1 Set 3'; Offhand3='Weapon 2 Set 3'}
  $apiBySlot = @{}
  foreach ($it in $ch.equipment) { if ($slotMap[$it.inventoryId]) { $apiBySlot[$slotMap[$it.inventoryId]] = $it.id } }
  foreach ($key in $slotMap.Values) {
    if ($key -match '^Weapon ') {
      $ws = if ($key -match 'Swap') { 2 } elseif ($key -match 'Set 3') { 3 } else { 1 }
      if ($ws -ne $weaponSet) { continue }
    }
    if (!$equipped.ContainsKey($key) -and !$apiBySlot.ContainsKey($key)) { continue }
    $uid = [regex]::Match([string]$equipped[$key], '(?m)^Unique ID: ([^\r\n]+)').Groups[1].Value.Trim()
    if (!$equipped.ContainsKey($key) -and $apiBySlot[$key]) { $omitted += $key; continue }
    if (!$uid -or $uid -ne $apiBySlot[$key]) { $mismatch += "$key 装备不符" }
  }
  if (!$mismatch -and $omitted) {
    Write-Warning "PoB 漏掉 $($omitted -join ', ')。下列明细来自 API，PoB 统计不可用于判断伤害或换装。"
    $ps = @{}
  }
  if ($mismatch) { Write-Warning "未合并 API 快照（$($mismatch -join '，')）。以下仅为 XML。"; $ch = $null }
}
if (!$ch) {
  if ($ApiOnly) { throw '没有完整的角色 API 快照。请在 PoB 选中角色并点 Items and Skills。' }
  '只读 XML。没有提供的需求或面板值需进游戏核对。'
  $fromXml = @()
  foreach ($key in ($equipped.Keys | Sort-Object)) {
    $raw = ($equipped[$key] -replace '(?m)^\s*Unique ID: [^\r\n]+\s*','')
    $lines = @($raw -split '\r?\n' | ForEach-Object { $_.Trim() })
    $title = if ($lines[0] -match 'RARE|UNIQUE') { $lines[1..2] -join ' / ' } else { $lines[1] }
    $fixed = @($lines | ForEach-Object { $_ -replace '^(\{[a-zA-Z]+\})+','' } | Where-Object { $_ -notmatch '\{(variant|range|craftedRange):|^Bonded:' })
    $fromXml += [pscustomobject]@{ inventoryId=$key; typeLine=$title; explicitMods=$fixed }
    if (!$Details) { $raw = ($raw -split '\r?\n' | Select-Object -First 3) -join ' / ' }
    if ($Details) { "[$key] $raw" }
  }
  $skills = Get-Poe2ActiveSet $root.Skills 'SkillSet' 'activeSkillSet'
  $idx = 0
  $activeSpec = if ($root.Tree) { $root.Tree.SelectNodes('Spec')[[Math]::Max(0,[int]$root.Tree.activeSpec-1)] }
  $treeCount = @(("$($activeSpec.nodes)" -split ',') | Where-Object { $_ -match '^\d+$' }).Count
  "已装备 $($equipped.Count) 件（含药剂和咒符），当前天赋树有 $treeCount 个节点记录（含起点，不能用来推算剩余点数）。"
  $utilities = @($fromXml | Where-Object { $_.inventoryId -match 'Flask|Charm' } | ForEach-Object { "$($_.inventoryId) $($_.typeLine)" })
  if ($utilities) { $utilities -join ' / ' }
  '-- 启用技能与辅助'
  foreach ($skill in $skills.Skill) {
    $idx++
    if (!$skill -or $skill.removed -eq 'true' -or $skill.enabled -eq 'false' -or $skill.GetAttribute("set$weaponSet") -eq 'false') { continue }
    $gemNames = @($skill.SelectNodes("Gem[not(@enabled='false')]") | ForEach-Object { "$($_.nameSpec) Lv$($_.level)" })
    if ($gemNames.Count) {
      $label = if ($idx -eq [int]$b.mainSocketGroup) { '[主技能] ' } else { '  ' }
      $label + ($gemNames -join ' + ')
    }
  }
  $ch = [pscustomobject]@{equipment=$fromXml}
  $ps = @{}
} else {
Show-Poe2Date $ApiDump
"== $($ch.name)  $($ch.class) Lv$($ch.level) ($($ch.league))"
if ($ApiOnly) { '仅 API，缺少 PoB 汇总数值，按第一武器组列装备。' }
}

# ---------- 装备 ----------
function Get-ModLines($item) {
  $out = @()
  foreach ($k in 'implicitMods', 'explicitMods', 'runeMods', 'enchantMods', 'craftedMods', 'desecratedMods', 'fracturedMods') {
    foreach ($md in @($item.$k)) { if ($md) { $t = if ($md -is [string]) { $md } else { $md.description }; if ($t) { $out += (Format-Poe2Mod $t) } } }
  }
  return $out
}
$attrNames = @{ Strength = 'Str'; Dexterity = 'Dex'; Intelligence = 'Int' }
# 需求名在 API 里是 "[Intelligence|Int]" 这种格式，统一成完整英文名
function Get-ReqName([string]$raw) {
  $nm = ($raw -replace '[\[\]]', '').Split('|')[0].Trim()
  switch ($nm) { 'Int' { 'Intelligence' } 'Str' { 'Strength' } 'Dex' { 'Dexterity' } default { $nm } }
}
$rows = @()
$resTotal = @{ Fire = 0; Cold = 0; Lightning = 0; Chaos = 0 }
foreach ($it in $ch.equipment) {
  if ($it.inventoryId -match 'MainInventory|ExpandedMainInventory') { continue }
  if (!$fromXml -and $it.inventoryId -match '^(Weapon|Offhand)([23]?)$') {
    $ws = if ($Matches[2]) { [int]$Matches[2] } else { 1 }
    if ($ws -ne $weaponSet) { continue }
  }
  $mods = @(Get-ModLines $it | ForEach-Object { $_ -split '\r?\n' })
  $res = @{ Fire = 0; Cold = 0; Lightning = 0; Chaos = 0 }; $att = @{ Str = 0; Dex = 0; Int = 0 }; $life = 0; $mana = 0
  foreach ($t in $mods) {
    if ($t -match '^\+?(\d+)% to all Elemental Resistances') { foreach ($e in 'Fire', 'Cold', 'Lightning') { $res[$e] += [int]$Matches[1] } }
    elseif ($t -match '^\+?(\d+)% to (Fire|Cold|Lightning|Chaos) Resistance') { $res[$Matches[2]] += [int]$Matches[1] }
    elseif ($t -match '^\+?(\d+)% to (Fire|Cold|Lightning) and (Fire|Cold|Lightning) Resistances') { $res[$Matches[2]] += [int]$Matches[1]; $res[$Matches[3]] += [int]$Matches[1] }
    if ($t -match '^\+?(\d+) to all Attributes') { foreach ($a in 'Str', 'Dex', 'Int') { $att[$a] += [int]$Matches[1] } }
    elseif ($t -match '^\+?(\d+) to (Strength|Dexterity|Intelligence)$') { $att[$attrNames[$Matches[2]]] += [int]$Matches[1] }
    elseif ($t -match '^\+?(\d+) to (Strength|Dexterity|Intelligence) and (Strength|Dexterity|Intelligence)$') { $att[$attrNames[$Matches[2]]] += [int]$Matches[1]; $att[$attrNames[$Matches[3]]] += [int]$Matches[1] }
    if ($t -match '^\+?(\d+) to maximum Life') { $life += [int]$Matches[1] }
    if ($t -match '^\+?(\d+) to maximum Mana') { $mana += [int]$Matches[1] }
  }
  if ($it.inventoryId -notmatch 'Flask|Charm') { foreach ($e in @($res.Keys)) { $resTotal[$e] += $res[$e] } }
  $req = @{}; foreach ($r in @($it.requirements)) { if ($r -and $r.values -and $r.values[0][0] -match '^\d+$') { $req[(Get-ReqName $r.name)] = [int]$r.values[0][0] } }
  $rows += [pscustomobject]@{ slot = $it.inventoryId; item = ('{0} / {1}' -f $it.name, $it.typeLine).Trim(' /'); rarity = $it.rarity; res = $res; att = $att; life = $life; mana = $mana; req = $req; mods = $mods }
}
""
"-- 装备（抗性 火/冰/电/混沌 | 属性 力/敏/智 | 生命 魔力 | 需求）"
foreach ($rw in $rows | Where-Object { $_.slot -notmatch 'Flask|Charm' }) {
  "{0,-11} {1,-44} 抗 {2,3}/{3,3}/{4,3}/{5,3} | 属 {6,3}/{7,3}/{8,3} | 命 {9,3} 蓝 {10,3} | 需求 {11}" -f $rw.slot, $rw.item.Substring(0, [Math]::Min(44, $rw.item.Length)), $rw.res.Fire, $rw.res.Cold, $rw.res.Lightning, $rw.res.Chaos, $rw.att.Str, $rw.att.Dex, $rw.att.Int, $rw.life, $rw.mana, (($rw.req.GetEnumerator() | Where-Object { $_.Key -ne 'Level' } | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ', ')
}
"已识别装备固定抗性（不含天赋与惩罚）：火 {0}  冰 {1}  电 {2}  混沌 {3}" -f $resTotal.Fire, $resTotal.Cold, $resTotal.Lightning, $resTotal.Chaos

if ($fromXml) { return }
if ($Details) {
  foreach ($rw in $rows) { "[$($rw.slot)] $($rw.item)  $($rw.mods -join ' | ')" }
}

# ---------- 宝石 ----------
""
"-- 技能与辅助（宝石需求）"
$gemReq = @()
foreach ($s in $ch.skills) {
  $all = @($s) + @($s.socketedItems | Where-Object { $_ })
  $line = @()
  foreach ($gm in $all) {
    $lv = ($gm.properties | Where-Object { $_.name -eq 'Level' } | Select-Object -First 1)
    $lvText = if ($lv) { $lv.values[0][0] } else { '' }
    $rq = @{}; foreach ($r in @($gm.requirements)) { if ($r -and $r.values -and $r.values[0][0] -match '^\d+$') { $rq[(Get-ReqName $r.name)] = [int]$r.values[0][0] } }
    $gemReq += [pscustomobject]@{ gem = $gm.typeLine; req = $rq }
    $cost = @($gm.properties | Where-Object { $_.name -in 'Cost','Reservation','Cost Multiplier' } | ForEach-Object { Format-Poe2Mod $_.values[0][0] })
    if ($cost) { $lvText = ("$lvText " + ($cost -join ',')).Trim() }
    $line += ('{0}{1}' -f $gm.typeLine, $(if ($lvText) { " ($lvText)" } else { '' }))
  }
  '  ' + ($line -join ' + ')
}

# ---------- 拿掉会不会出问题 ----------
""
"-- 拿掉某件装备后，属性还够不够（只算装备上的固定属性，不算百分比加成）"
if (!$ps.Count) { '缺少可靠的属性汇总，需核对游戏面板。' }
if ($ps.Str -and $ps.Dex -and $ps.Int) {
  $cur = @{ Str = [int]$ps.Str; Dex = [int]$ps.Dex; Int = [int]$ps.Int }
  $full = @{ Str = 'Strength'; Dex = 'Dexterity'; Int = 'Intelligence' }
  foreach ($rw in $rows | Where-Object { $_.slot -notmatch 'Flask|Charm' }) {
    $msgs = @()
    foreach ($a in 'Str', 'Dex', 'Int') {
      if ($rw.att[$a] -le 0) { continue }
      $after = $cur[$a] - $rw.att[$a]
      $needers = @()
      foreach ($o in $rows) { if ($o.slot -ne $rw.slot -and $o.req[$full[$a]] -gt $after) { $needers += "$($o.slot) 要 $($o.req[$full[$a]])" } }
      foreach ($g in $gemReq) { if ($g.req[$full[$a]] -gt $after) { $needers += "$($g.gem) 要 $($g.req[$full[$a]])" } }
      if ($needers) { $msgs += "{0} {1}->{2}，不够：{3}" -f $a, $cur[$a], $after, (($needers | Select-Object -Unique) -join '；') }
    }
    if ($msgs) { "  ✗ 拿掉 {0}（{1}）: {2}" -f $rw.slot, $rw.item, ($msgs -join ' | ') } else { "  {0}（{1}）未发现固定属性缺口，仍需复核" -f $rw.slot, $rw.item }
  }
}
