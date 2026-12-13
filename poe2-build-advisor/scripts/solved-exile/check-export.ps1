# 对本次网页导出执行本地校验。文件通过后上层才会发布为 XML。
param([Parameter(Mandatory)][string]$Candidate,[Parameter(Mandatory)][ValidateRange(1,100)][int]$PageLevel)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=New-Object Text.UTF8Encoding($false)
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'poe2-lib.ps1')
try {
  $cfg=$Poe2Cfg.solvedExile
  $doc=Read-Poe2Xml ([IO.File]::ReadAllText($Candidate))
  $r=$doc.PathOfBuilding2
  if($r.Build.className -ne $cfg.baseClass -or (Get-Poe2Ascendancy $r.Build) -ne $cfg.ascendancy) {throw 'CLASS'}
  $level=[int]$r.Build.level
  if($level -ne $PageLevel -or $level -lt [int]$cfg.minLevel -or $level -gt 100) {throw 'LEVEL'}
  $summary=Test-Poe2ExportData $r $cfg.bridge.character -RequireWeapon
  $WarningPreference='SilentlyContinue'
  $prev=Get-SolvedExileExport
  $before=if($prev){$prev.FullName}else{$cfg.baseline}
  if($before -and (Test-Path -LiteralPath $before)){
    $prior=(Read-Poe2Xml ([IO.File]::ReadAllText($before))).PathOfBuilding2
    if([int]$prior.Build.level -gt $level){throw 'LEVEL_REGRESSION'}
  }
  $summary | ConvertTo-Json -Compress
} catch { if($_.Exception.Message -cmatch '^[A-Z_]+$'){Write-Output $_.Exception.Message}else{Write-Output 'INVALID_XML'};exit 1 }
