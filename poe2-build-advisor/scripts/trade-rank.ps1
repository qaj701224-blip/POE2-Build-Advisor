# 仅处理本地可见候选，价格从低到高。输入格式见 references/05-trade.md。
param([Parameter(Mandatory)][string]$Items, [string]$Profile = '',
      [ValidateRange(1,1000)][int]$Top = 8, [ValidateRange(1,1000)][int]$CheapN = 20,
      [ValidateRange(1,1000)][int]$MaxLoad = 100)
. "$PSScriptRoot\poe2-lib.ps1"
if (!$Profile) { $Profile = Get-Poe2CfgValue 'profile' 'example' }
$path = Join-Path $PSScriptRoot "profiles\$Profile.json"
if ($Profile -eq 'example') { Write-Warning '这是示例权重，尚未按当前 BD 校准。' }
& node (Join-Path $PSScriptRoot 'trade\rank-results.js') (Get-Item -LiteralPath $Items).FullName $path $Top $CheapN $MaxLoad
if ($LASTEXITCODE) { throw '候选评分失败，请检查输入格式。' }
