<#
把已核验的扩展导出渲染为本机 HTML。只更新助手生成的报告文件。
#>
param([string]$Build='',[string]$SyncBackup='')
$ErrorActionPreference='Stop'
. "$PSScriptRoot\poe2-lib.ps1"
function ConvertTo-SafeLabel([string]$Value) { [Net.WebUtility]::HtmlEncode($Value) }
$cfg=$Poe2Cfg.solvedExile
$here=$cfg.bridge.folder
if(!$Build){$Build=(Get-SolvedExileExport).FullName}
$src=Get-Item -LiteralPath $Build
if($src.DirectoryName -ne $here -or $src.Extension -ne '.xml'){throw '需要已核验的网页自动导出。'}
$meta=[IO.File]::ReadAllText([IO.Path]::ChangeExtension($src.FullName,'stats.json')) | ConvertFrom-Json
$root=(Read-Poe2Xml ([IO.File]::ReadAllText($src.FullName))).PathOfBuilding2
if($meta.source -ne 'Solved Exile' -or $meta.sha256 -ne (Get-FileHash -LiteralPath $src.FullName).Hash -or $meta.character -ne $cfg.bridge.character -or [int]$root.Build.level -ne [int]$meta.level -or (Get-Poe2Ascendancy $root.Build) -ne $cfg.ascendancy -or $root.Build.className -ne $cfg.baseClass){ throw '报告来源或校验值不匹配。' }
$then=@(Get-SolvedExileExport -All | Where-Object { $_.FullName -ne $src.FullName -and $_.LastWriteTimeUtc -le $src.LastWriteTimeUtc })
$prev=if($SyncBackup){
  $prior=Get-Item -LiteralPath $SyncBackup
  if ($prior.DirectoryName -ne (Join-Path $here 'Backups') -or $prior.Name -notmatch '^before-\d+\.xml$' -or
      ($prior.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '同步备份路径不符。' }
  $stamp=[IO.File]::ReadAllText([IO.Path]::ChangeExtension($prior.FullName,'stats.json')) | ConvertFrom-Json
  if ($stamp.source -ne 'Solved Exile local backup' -or $stamp.sha256 -ne (Get-FileHash -LiteralPath $prior.FullName).Hash) {
    throw '同步备份校验失败。'
  }
  $prior.FullName
}elseif($then.Count){$then[0].FullName}else{$cfg.baseline}
$classLabel=if($root.Build.ascendClassName -and $root.Build.ascendClassName -ne 'None'){$root.Build.ascendClassName}else{$root.Build.className}
$when=([DateTimeOffset]$meta.at).ToLocalTime().ToString('yyyy-MM-dd  HH:mm:ss')
$summary='尚无历史快照'
$delta='<p>从下一次成功导入开始比较。</p>'
if($prev -and (Test-Path -LiteralPath $prev -PathType Leaf)){
  $older=(Read-Poe2Xml ([IO.File]::ReadAllText($prev))).PathOfBuilding2
  $prevDate=(Get-Item -LiteralPath $prev).LastWriteTime.ToString('MM-dd HH:mm')
  $summary="对照 $prevDate 的 $([int]$older.Build.level) 级快照"
  $changes=@(& "$PSScriptRoot\compare-exports.ps1" -Current $src.FullName -Previous $prev | Select-Object -Skip 2)
  $plus=@();$minus=@();$other=@()
  foreach($l in $changes){
    if($l -match '^当前\s+(.+)$'){ $plus += $Matches[1] }
    elseif($l -match '^之前\s+(.+)$'){ $minus += $Matches[1] }
    elseif($l -match '两份 XML 的内容相同'){ $other+='本次已完成导入，构筑内容与上次相同。' }
    else{ $other+=$l }
  }
  if($root.Items.OuterXml -ceq $older.Items.OuterXml -and !$other.Contains('本次已完成导入，构筑内容与上次相同。')){$other+='装备及药剂未变'}
  $delta=($other|ForEach-Object {"<span class='chip'>$(ConvertTo-SafeLabel $_)</span>"}) -join ''
  if($plus.Count -or $minus.Count){
    $delta+="<div class='cols'><div><h3>之前的技能</h3>$((@($minus|ForEach-Object {"<p>$(ConvertTo-SafeLabel $_)</p>"})) -join '')</div><div><h3>当前的技能</h3>$((@($plus|ForEach-Object {"<p>$(ConvertTo-SafeLabel $_)</p>"})) -join '')</div></div>"
  }
}
$items=Get-Poe2ActiveSet $root.Items 'ItemSet' 'activeItemSet'
$gemset=Get-Poe2ActiveSet $root.Skills 'SkillSet' 'activeSkillSet'
$active=if($items.weaponSet){[int]$items.weaponSet}elseif($items.useSecondWeaponSet -eq 'true'){2}else{1}
$names=@{'Weapon 1'='主手';'Weapon 2'='副手';'Helmet'='头盔';'Body Armour'='胸甲';'Gloves'='手套';'Boots'='鞋';'Amulet'='项链';'Belt'='腰带';'Ring 1'='戒指 1';'Ring 2'='戒指 2';'Charm 1'='咒符 1';'Charm 2'='咒符 2';'Charm 3'='咒符 3';'Flask 1'='药剂 1';'Flask 2'='药剂 2'}
$db=@{}
foreach($it in $root.SelectNodes('Items/Item')){$db[$it.GetAttribute('id')]=$it.InnerText.Trim()}
$equipment=foreach($slot in $items.SelectNodes("Slot[@itemId!='0']")){
  if($slot.name -match '^Weapon '){
    $group=if($slot.name -match 'Swap'){2}elseif($slot.name -match 'Set 3'){3}else{1}
    if($group -ne $active){continue}
  }
  $id=[string]$slot.itemId;$raw=$db[$id] -replace '(?m)^\s*Unique ID: [^\r\n]+\s*',''
  $lines=$raw -split '\r?\n';$name=$lines[1]
  $slotName=if($names[$slot.name]){$names[$slot.name]}else{$slot.name}
  "<details><summary><span>$(ConvertTo-SafeLabel $slotName)</span> $(ConvertTo-SafeLabel $name)</summary><pre>$(ConvertTo-SafeLabel $raw)</pre></details>"
}
$main='';$k=0
$skills=foreach($group in $gemset.SelectNodes('Skill')){
  $k++;if($group.enabled -eq 'false' -or $group.removed -eq 'true' -or $group.GetAttribute("set$active") -eq 'false'){ continue }
  $g=@($group.SelectNodes("Gem[not(@enabled='false')]")|ForEach-Object { "$($_.nameSpec) Lv$($_.level)" })
  if(!$g.Count){continue}
  $focus=if($k -eq [int]$root.Build.mainSocketGroup){$main=$g[0];'mainSkill'}else{''}
  $supports=($g|Select-Object -Skip 1) -join ' · '
  "<div class='gem $focus'><b>$(ConvertTo-SafeLabel $g[0])</b><p>$(ConvertTo-SafeLabel $supports)</p></div>"
}
$values=[ordered]@{life='生命';es='能量护盾';mana='魔力';armour='护甲';evasion='闪避';lifeRegen='生命秒回';manaRegen='魔力秒回';spirit='精魂'}
$cards=foreach($v in $values.Keys){$value=[string]$meta.stats.$v;if($value){"<div><small>$($values[$v])</small><strong>$(ConvertTo-SafeLabel $value)</strong></div>"}}
$ele=[ordered]@{fire='火焰';cold='冰霜';lightning='闪电';chaos='混沌'}
$res=foreach($v in $ele.Keys){
  $value=[string]$meta.stats.$v
  if($value){"<div class='$v'><small>$($ele[$v])</small><strong>$(ConvertTo-SafeLabel ($value.Split('/')[0]))</strong></div>"}
}
$fixed=(& "$PSScriptRoot\char-report.ps1" -Build $Build -XmlOnly | Where-Object {$_ -match '^已识别装备固定抗性'} | Select-Object -First 1) -replace '^.*?：',''
$fixed=$fixed -replace '(\d+)','$1%' -replace '\s{2,}','　'
$hint=if($meta.partial22820){"<p class='note'>网站未计入任务奖励 22820「部族遗物」。咒符槽、充能和持续时间以游戏为准。</p>"}else{''}
if($meta.importNotice){$hint+="<p class='note'>模拟面板可能不完整。$(ConvertTo-SafeLabel $meta.importNotice)</p>"}
$link=[Uri]::EscapeDataString($src.Name)
$path=Join-Path $here '最新BD.html'
$marker='<!-- poe2-build-advisor local-report-v1 -->'
if(Test-Path -LiteralPath $path){
  $existing=Get-Item -LiteralPath $path
  if($existing.Attributes -band [IO.FileAttributes]::ReparsePoint -or !(Get-Content -LiteralPath $path -TotalCount 1 -Encoding UTF8).StartsWith($marker)){throw '目标文件已存在且不属于此脚本。'}
}

$html=@"
$marker
<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none';style-src 'unsafe-inline';base-uri 'none'"><title>$(ConvertTo-SafeLabel $meta.character) · 最新 BD</title>
<style>
:root{color-scheme:dark;--bg:#0b121a;--panel:#101e2b;--border:#243848;--fg:#f1f4f6;--dim:#a9bccd;--blue:#8edbff;--gold:#f5cd88}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:16px/1.6 system-ui,"Microsoft YaHei",sans-serif}main{max-width:1140px;padding:34px 5vw 75px;margin:auto}nav,header{display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:14px}nav{padding-bottom:16px;border-bottom:1px solid var(--border);letter-spacing:.05em;font-size:14px;color:var(--gold)}a{color:var(--blue);text-underline-offset:4px}header{padding:28px 0 23px}h1,h2,h3,p{margin:0}h1{font-size:clamp(25px,4vw,38px)}h2{margin:28px 0 12px;font-size:21px}h3{font-size:15px;color:var(--gold)}p,small,footer{color:var(--dim);font-size:14px;overflow-wrap:anywhere}small{display:block}.level{border:1px solid #9d8055;padding:7px 16px;color:var(--gold);border-radius:8px;font-size:18px}section{background:var(--panel);border:1px solid var(--border);border-radius:12px;padding:20px 23px}strong{display:block;font-size:25px;font-variant-numeric:tabular-nums}.metrics{display:grid;grid-template-columns:repeat(auto-fit,minmax(90px,1fr));gap:14px}.cols,.lower{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:16px}.cols{border-top:1px solid var(--border);margin-top:10px;padding-top:14px}.cols p{margin-top:5px}.res{grid-template-columns:repeat(4,1fr);padding:15px 0 10px;border-top:1px solid var(--border);margin-top:14px}.fire strong{color:#f39470}.cold strong,.mainSkill,.chip{color:var(--blue)}.lightning strong{color:var(--gold)}.chaos strong{color:#cdaaff}.chip{display:inline-block;padding:5px 12px;background:#1b3548;border-radius:6px;margin:0 10px 6px 0}.note{border-left:2px solid var(--gold);padding-left:12px;margin-top:12px}.gem,details{border-bottom:1px solid var(--border);padding:10px 0;overflow-wrap:anywhere}.gem:first-child,details:first-child{padding-top:0}.gem:last-child,details:last-child{border:0;padding-bottom:0}.gem b{font-size:15px}summary{cursor:pointer;font-size:15px}summary span{display:inline-block;color:var(--gold);min-width:70px}pre{white-space:pre-wrap;overflow-wrap:anywhere;background:#0c1721;color:var(--dim);font-size:13px;padding:12px;border-radius:6px}footer{padding-top:27px}.grand{font-size:16px;color:var(--blue)}@media(max-width:760px){.cols,.lower{grid-template-columns:1fr}main{padding:22px 15px}section{padding:16px}strong{font-size:21px}.res{gap:9px}.metrics:not(.res){grid-template-columns:repeat(3,1fr)}}
</style></head><body><main>
<nav><span>POE 2　/　SOLVED EXILE</span><a href="$link" download>本次 XML ↓</a></nav>
<header><div><h1>$(ConvertTo-SafeLabel $meta.character)</h1><p class="grand">$(ConvertTo-SafeLabel $main)　·　武器组 $active</p><p>网页导入完成　$when</p></div><div class="level">$(ConvertTo-SafeLabel $classLabel)　$([int]$meta.level) 级</div></header>
<section><div class="metrics">$($cards -join '')</div>
<div class="metrics res">$($res -join '')</div>
<p>以上为网页模拟面板，受章节和配置影响。实际数值请以游戏内为准。</p><p>装备固定抗性　$(ConvertTo-SafeLabel $fixed)</p>$hint</section>
<h2>与上次比较</h2><section><p style="margin-bottom:11px">$summary</p>$delta</section>
<div class="lower"><div><h2>实装与咒符</h2><section>$($equipment -join '')</section></div><div><h2>启用技能与辅助</h2><section>$($skills -join '')</section></div></div>
<footer>点装备名称可展开看词缀。向 Codex 说「更新 BD」，成功后重新打开或刷新此文件。更新失败会保留上次成功的版本。</footer>
</main></body></html>
"@
$temp=Join-Path $here ('view-'+[guid]::NewGuid().ToString('N')+'.tmp')
[IO.File]::WriteAllText($temp,$html,[Text.UTF8Encoding]::new($false))
if([IO.File]::Exists($path)){[IO.File]::Replace($temp,$path,[System.Management.Automation.Language.NullString]::Value)}else{[IO.File]::Move($temp,$path)}
"本机报告  $path"
