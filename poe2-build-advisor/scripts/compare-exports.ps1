<#
比较同一名角色本地最新两次有效的 Solved Exile 导出，忽略单纯的显示与文件名变化。
只读文件，支持 -Current 和 -Previous 显式指定。比较全部槽位，不把备用组当成当前装备。
#>
param([string]$Current = '',[string]$Previous = '')
. "$PSScriptRoot\poe2-lib.ps1"

function Get-ExportSummary([string]$Path) {
  $file = Get-Item -LiteralPath $Path -ErrorAction Stop
  if (!$file.Length -or $file.Length -gt 16MB) { throw '快照文件长度不正确。' }
  $xml = (Read-Poe2Xml ([IO.File]::ReadAllText($file.FullName))).PathOfBuilding2
  $items = Get-Poe2ActiveSet $xml.Items 'ItemSet' 'activeItemSet'
  $skills = Get-Poe2ActiveSet $xml.Skills 'SkillSet' 'activeSkillSet'
  $spec = $xml.Tree.SelectNodes('Spec')[[Math]::Max(0,[int]$xml.Tree.activeSpec-1)]
  if (!$items -or !$skills -or !$spec.nodes) { throw '无法比较缺少天赋、装备或技能的文件。' }
  $lookup = @{}
  foreach ($it in $xml.SelectNodes('Items/Item')) {
    $lines = @($it.InnerText.Trim() -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^(Unique ID|Item Level):' })
    $title = if ($lines[0] -match 'RARE|UNIQUE') { $lines[1..2] -join ' / ' } else { $lines[1] }
    $lookup[$it.GetAttribute('id')] = [pscustomobject]@{ Name=$title; Text=($lines -join "|") }
  }
  $slots = @{}
  foreach ($slot in $items.SelectNodes("Slot[@itemId!='0']")) {
    if (!$lookup[$slot.itemId]) { throw "无法识别 $($slot.name) 的装备。" }
    $slots[$slot.name]=$lookup[$slot.itemId]
  }
  $sets = @()
  $index = 0
  $main = ''
  foreach ($skill in $skills.SelectNodes('Skill')) {
    $index++
    if ($skill.enabled -eq 'false' -or $skill.removed -eq 'true') { continue }
    $list = @($skill.SelectNodes("Gem[not(@enabled='false')]") | ForEach-Object {
      $quality = if ([int]$_.quality -gt 0) { " Q$($_.quality)" } else { '' }
      "$($_.nameSpec) Lv$($_.level)$quality"
    })
    if (!$list.Count) { continue }
    if ($index -eq [int]$xml.Build.mainSocketGroup) { $main=$list[0] }
    $groups = @(1,2,3 | Where-Object { $skill.GetAttribute("set$_") -eq 'false' })
    $tag = if ($groups.Count) { '（组 ' + ($groups -join ',') + ' 停用）' } else { '' }
    $sets += ($list -join ' + ') + $tag
  }
  if (!$slots.Count -or !$sets.Count) { throw '缺少实装槽位或启用技能。' }
  $points = @($spec.nodes -split ',' | Where-Object { $_ -match '^\d+$' })
  foreach ($group in 1,2,3) {
    $sub = $spec.SelectSingleNode("WeaponSet$group")
    if ($sub -and $sub.nodes) { $points += @($sub.nodes -split ',' | Where-Object { $_ -match '^\d+$' } | ForEach-Object { "组$group/$_" }) }
  }
  $ws = if ($items.weaponSet) { [int]$items.weaponSet } elseif ($items.useSecondWeaponSet -eq 'true') { 2 } elseif ($xml.Items.weaponSet) { [int]$xml.Items.weaponSet } else { 1 }
  [pscustomobject]@{
    File=$file; Job="$($xml.Build.className)/$(Get-Poe2Ascendancy $xml.Build)"; Level=[int]$xml.Build.level
    Slots=$slots; Gems=$sets; Main=$main; Points=$points; Mastery=[string]$spec.masteryEffects; WeaponSet=$ws
  }
}
if (!$Current) {
  $files = @(Get-SolvedExileExport -All)
  if (!$files.Count) { '没有匹配的 Solved Exile 导出，跳过变化比较。'; return }
  $Current = $files[0].FullName
  if (!$Previous -and $files.Count -gt 1) { $Previous=$files[1].FullName }
}
if (!$Previous) { $Previous = $Poe2Cfg.solvedExile.baseline }
if (!$Previous -or !(Test-Path -LiteralPath $Previous -PathType Leaf)) { '只有当前导出，没有可比较的历史快照。'; return }
$now = Get-ExportSummary $Current
$old = Get-ExportSummary $Previous
if ($now.Job -ne $old.Job -or $now.Level -lt $old.Level) { throw '职业、升华或等级顺序有冲突，已停止比较。' }
if ($now.File.LastWriteTimeUtc -lt $old.File.LastWriteTimeUtc) { throw '当前导出比对照文件更早，请先核对角色和导出时间。' }
"对照  {0}  {1:MM-dd HH:mm:ss}  Lv{2}" -f $old.File.Name,$old.File.LastWriteTime,$old.Level
"本次  {0}  {1:MM-dd HH:mm:ss}  Lv{2}" -f $now.File.Name,$now.File.LastWriteTime,$now.Level
if ((Get-FileHash -LiteralPath $now.File.FullName).Hash -eq (Get-FileHash -LiteralPath $old.File.FullName).Hash) {
  '两份 XML 的内容相同。文件时间不能证明网站已重新导入游戏角色。'; return
}
$changes = @()
if ($old.Level -ne $now.Level) { $changes += "等级  $($old.Level) → $($now.Level)" }
if ($old.WeaponSet -ne $now.WeaponSet) { $changes += "武器组  $($old.WeaponSet) → $($now.WeaponSet)" }
if ($old.Main -ne $now.Main) { $changes += "主技能  $($old.Main) → $($now.Main)" }
$shared = 0
foreach ($slot in ((@($old.Slots.Keys)+@($now.Slots.Keys)) | Sort-Object -Unique)) {
  $a = $old.Slots[$slot]; $b = $now.Slots[$slot]
  if ($a.Text -ceq $b.Text) { if ($slot -notmatch 'Charm|Flask') { $shared++ }; continue }
  $changes += if (!$a) { "$slot  新增 $($b.Name)" } elseif (!$b) { "$slot  移除 $($a.Name)" } elseif ($a.Name -ceq $b.Name) {
    "$slot  $($b.Name) 的词缀、插槽或其他属性变化"
  } else { "$slot  $($a.Name) → $($b.Name)" }
}
if (!$shared) { Write-Warning '没有相同的非消耗品装备，XML 缺少角色身份，请先确认是否为同一角色。' }
foreach ($diff in (Compare-Object -ReferenceObject $old.Gems -DifferenceObject $now.Gems)) {
  $label = if ($diff.SideIndicator -eq '=>') { '当前' } else { '之前' }
  $changes += "$label  $($diff.InputObject)"
}
$add = @($now.Points | Where-Object { $_ -notin $old.Points })
$remove = @($old.Points | Where-Object { $_ -notin $now.Points })
if ($add.Count) { $changes += '天赋新增  ' + ($add -join ', ') }
if ($remove.Count) { $changes += '天赋移除  ' + ($remove -join ', ') }
if ($old.Mastery -ne $now.Mastery) { $changes += "天赋选项  $($old.Mastery) → $($now.Mastery)" }
if ($changes.Count) { $changes } else { '未发现等级、装备、技能组和天赋节点变化。请核对网页是否已重新导入。' }
