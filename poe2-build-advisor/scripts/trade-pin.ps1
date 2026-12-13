<#
trade-pin.ps1 —— 给某一件具体装备生成"直达链接"（打开就只剩这一件）

为什么需要：市集结果页默认只显示前 10 件，稀有装备的名字也不能搜，用户按名字 Ctrl+F 找不到。
做法：用"底子名 + 这件独有的几个词缀最低值"精确筛选。数值取自 trade-rank 排名结果的 parts。
用法：
  .\trade-pin.ps1 -Base 'Steelpoint Shoes' -Mods life=139,mana=114,ms=30
  可用的键：life mana ms regen str dex int chaosres manakill es ev ar（es/ev/ar 是底子防御值）
不限价格和状态以外的条件；默认只看能直接购买的（-Any 改为任何状态）。
#>
param([Parameter(Mandatory)][string]$Base, [string[]]$Mods = @(), [switch]$Any)
. "$PSScriptRoot\poe2-lib.ps1"
$map = @{
  life = 'explicit.stat_3299347043'; mana = 'explicit.stat_1050105434'; ms = 'pseudo.pseudo_increased_movement_speed'
  regen = 'explicit.stat_3325883026'; str = 'pseudo.pseudo_total_strength'; dex = 'pseudo.pseudo_total_dexterity'; int = 'pseudo.pseudo_total_intelligence'
  chaosres = 'pseudo.pseudo_total_chaos_resistance'; manakill = 'explicit.stat_1368271171'
}
$stats = New-Object System.Collections.ArrayList
$equip = [ordered]@{}
# 兼容两种调用方式：PowerShell 里直接调用时 life=139,mana=114 会被拆成数组；
# 用 powershell -File 调用时整串是一个字符串。统一按逗号 / 分号 / 空格再拆一次。
$pairs = @($Mods | ForEach-Object { $_ -split '[,;\s]+' } | Where-Object { $_ })
foreach ($m in $pairs) {
  $kv = $m -split '='; $key = $kv[0].Trim().ToLower(); $val = 0.0
  if ($kv.Count -ne 2 -or -not [double]::TryParse($kv[1].Trim(), [ref]$val)) { throw "-Mods 写法不对：'$m'，应为 键=数字，例如 life=139,mana=114,ms=30" }
  if ($key -in 'es', 'ev', 'ar') { $equip[$key] = [ordered]@{ min = $val } }
  elseif ($map.ContainsKey($key)) { [void]$stats.Add([ordered]@{ id = $map[$key]; value = [ordered]@{ min = $val } }) }
  else { throw "unknown key '$key' (use: $($map.Keys -join ' ') es ev ar)" }
}
$query = [ordered]@{ status = [ordered]@{ option = $(if ($Any) { 'any' } else { 'securable' }) }; type = $Base; stats = @([ordered]@{ type = 'and'; filters = $stats }) }
if ($equip.Count) { $query.filters = [ordered]@{ equipment_filters = [ordered]@{ filters = $equip } } }
$json = ConvertTo-Json -InputObject $query -Depth 10 -Compress
ConvertTo-Poe2TradeUrl $json
