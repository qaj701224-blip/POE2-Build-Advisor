<#
trade-link.ps1 —— 生成 PoE2 市集"随便买"搜索链接

用法：
  .\trade-link.ps1 -Spec example-boots-strict              # 用 trade-presets\ 下的预设（不写 .json）
  .\trade-link.ps1 -Spec .\x.json -MaxLevel 60 -PriceMax 2 # 临时覆盖等级 / 价格上限（剧情阶段别设）
  .\trade-link.ps1 -FindStat 'mana'                         # 查词缀原文（找到后写进预设）
  .\trade-link.ps1 -Decode '<市集网址>'                      # 解码我们生成的网址，看里面的条件

预设文件格式（JSON，UTF-8）：
{
  "name": "说明", "category": "accessory.ring", "maxLevel": 54,
  "status": "instant",                // instant=只看能直接购买 | instant_or_online | online | any
  "price": { "max": 5 },             // 剧情阶段不要写！写了 currency 就只看用这种通货标价的，其他通货标价的全被排除
  "rarity": "nonunique",             // 可省略
  "and":   [ { "stat": "+# total to Intelligence", "min": 12 } ],
  "count": [ { "min": 1, "stats": [ { "stat": "#% total to Fire Resistance", "min": 20 } ] } ],
  "not":   [ { "stat": "..." } ]
}
stat 写词缀原文（与 Exiled Exchange 2 的 ref 一致，用 -FindStat 查），也可以直接写 "id"。
"kind" 可指定 explicit / implicit / pseudo，默认优先 pseudo（总计类）再 explicit。

做"随便买"链接的原则：
  - 每个硬性需求都设最低值（生命、抗性、属性需求、补蓝等），让结果里每一件都比现有装备好；
  - 只看能直接购买的（status=instant）；剧情阶段不设价格上限，市集默认按价格从低到高排，再用 trade-rank 在最便宜的一批里挑分最高的；
  - 生成后在用户允许读取的页面核对前几条，确认数量合适、都符合要求，再发给用户。
#>
param(
  [string]$Spec, [int]$MaxLevel = 0, [double]$PriceMax = -1, [string]$Currency = '',
  [string]$Decode, [string]$FindStat
)
. "$PSScriptRoot\poe2-lib.ps1"

if ($FindStat) { Find-Poe2TradeStat $FindStat -List; return }
if ($Decode) { ConvertFrom-Poe2TradeUrl $Decode; return }
if (-not $Spec) { throw 'need -Spec <preset name or json path>' }

$specPath = if (Test-Path -LiteralPath $Spec) { (Get-Item -LiteralPath $Spec).FullName } else { Join-Path $PSScriptRoot "trade-presets\$Spec.json" }
$cfg = [IO.File]::ReadAllText($specPath, [Text.Encoding]::UTF8) | ConvertFrom-Json

$statusMap = @{ instant = 'securable'; instant_or_online = 'available'; online = 'online'; any = 'any' }
$statusOpt = if ($cfg.status) { $statusMap[$cfg.status] } else { 'securable' }
if (-not $statusOpt) { $statusOpt = $cfg.status }

function New-StatFilter($entry) {
  $sid = if ($entry.id) { $entry.id } elseif ($entry.kind) { Find-Poe2TradeStat $entry.stat -Kind $entry.kind } else { Find-Poe2TradeStat $entry.stat }
  $f = [ordered]@{ id = $sid }
  $val = [ordered]@{}
  if ($entry.PSObject.Properties['min']) { $val.min = $entry.min }
  if ($entry.PSObject.Properties['max']) { $val.max = $entry.max }
  if ($val.Count) { $f.value = $val }
  return $f
}

$groups = New-Object System.Collections.ArrayList
$andList = New-Object System.Collections.ArrayList
foreach ($e in @($cfg.and)) { if ($e) { [void]$andList.Add((New-StatFilter $e)) } }
[void]$groups.Add([ordered]@{ type = 'and'; filters = $andList })
foreach ($cg in @($cfg.PSObject.Properties['count'].Value)) {
  if (-not $cg) { continue }
  $cl = New-Object System.Collections.ArrayList
  foreach ($e in @($cg.stats)) { [void]$cl.Add((New-StatFilter $e)) }
  [void]$groups.Add([ordered]@{ type = 'count'; value = [ordered]@{ min = $cg.min }; filters = $cl })
}
# 加权求和（按个人评分标准打总分，总分低于 min 的不显示）：
#   "weight": { "min": 250, "stats": [ { "stat": "# to maximum Life", "w": 1 }, { "stat": "#% increased Movement Speed", "w": 4 } ] }
if ($cfg.weight) {
  $wl = New-Object System.Collections.ArrayList
  foreach ($e in @($cfg.weight.stats)) {
    $sid = if ($e.id) { $e.id } elseif ($e.kind) { Find-Poe2TradeStat $e.stat -Kind $e.kind } else { Find-Poe2TradeStat $e.stat }
    [void]$wl.Add([ordered]@{ id = $sid; value = [ordered]@{ weight = $e.w } })
  }
  [void]$groups.Add([ordered]@{ type = 'weight'; value = [ordered]@{ min = $cfg.weight.min }; filters = $wl })
}
if ($cfg.not) {
  $nl = New-Object System.Collections.ArrayList
  foreach ($e in @($cfg.not)) { [void]$nl.Add((New-StatFilter $e)) }
  [void]$groups.Add([ordered]@{ type = 'not'; filters = $nl })
}

$filters = [ordered]@{}
$typeF = [ordered]@{}
if ($cfg.category) { $typeF.category = [ordered]@{ option = $cfg.category } }
if ($cfg.rarity) { $typeF.rarity = [ordered]@{ option = $cfg.rarity } }
if ($typeF.Count) { $filters.type_filters = [ordered]@{ filters = $typeF } }
$lvl = if ($MaxLevel -gt 0) { $MaxLevel } else { $cfg.maxLevel }
$reqF = [ordered]@{}
if ($lvl) { $reqF.lvl = [ordered]@{ max = $lvl } }
# 属性需求上限（保证买到就能穿）：预设里写 "maxStr" / "maxDex" / "maxInt"
foreach ($pair in @(@('maxStr', 'str'), @('maxDex', 'dex'), @('maxInt', 'int'))) { if ($cfg.PSObject.Properties[$pair[0]]) { $reqF[$pair[1]] = [ordered]@{ max = $cfg.($pair[0]) } } }
if ($reqF.Count) { $filters.req_filters = [ordered]@{ filters = $reqF } }
$pmax = if ($PriceMax -ge 0) { $PriceMax } elseif ($cfg.price) { $cfg.price.max } else { $null }
$pcur = if ($Currency) { $Currency } elseif ($cfg.price -and $cfg.price.currency) { $cfg.price.currency } else { '' }
if ($pmax -ne $null) {
  $pf = [ordered]@{ max = $pmax }; if ($pcur) { $pf.option = $pcur }
  $filters.trade_filters = [ordered]@{ filters = [ordered]@{ price = $pf } }
}

$query = [ordered]@{ status = [ordered]@{ option = $statusOpt }; stats = $groups; filters = $filters }
$json = ConvertTo-Json -InputObject $query -Depth 12 -Compress
$url = ConvertTo-Poe2TradeUrl $json

"== $($cfg.name)"
"status: $statusOpt | category: $($cfg.category) | maxLevel: $lvl | price: " + $(if ($pmax -ne $null) { "max $pmax $pcur" } else { '不限（按价格从低到高排）' })
foreach ($g2 in $groups) { "  [{0}{1}] {2}" -f $g2.type, $(if ($g2.value) { ' >=' + $g2.value.min } else { '' }), (($g2.filters | ForEach-Object { $_.id + $(if ($_.value) { ' ' + (($_.value.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ',') } else { '' }) }) -join ' ; ') }
"JSON: $json"
"URL:  $url"
