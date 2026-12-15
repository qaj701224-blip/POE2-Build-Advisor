<#
在玩家的 Chrome 里通过本机扩展更新一次，不常驻。只读报告可直接调用 char-report.ps1。
-Check 仅检查扩展连接。-Inspect 只找角色，不点导入。设置 syncTitle 时同步当前角色，否则从已授权账号导入。
#>
param([switch]$Check,[switch]$Inspect,[switch]$Details)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\poe2-lib.ps1"
if(!$Poe2Cfg.solvedExile.bridge.folder -or !$Poe2Cfg.solvedExile.bridge.character){throw '请先按 README 用 install.ps1 绑定角色。'}
if($Check -and $Inspect){throw '请选择一种检测方式。'}
$mode=if($Check){'check'}elseif($Inspect){'inspect'}else{'refresh'}
$node=(Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$cli=Join-Path $PSScriptRoot 'solved-exile\refresh.cjs'
$started=[datetime]::UtcNow.AddSeconds(-2)
$oldEncoding=[Console]::OutputEncoding
try {
  [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
  $status=$null
  & $node $cli $mode | ForEach-Object {
    if($_.StartsWith('{"source":')){ $status=$_ | ConvertFrom-Json }else{Write-Output $_}
  }
  $code=$LASTEXITCODE
} finally {[Console]::OutputEncoding=$oldEncoding}
if($code -ne 0) { throw '本次网页更新没有完成。请保留之前的导出，不能当作本次实装。' }
if($mode -ne 'refresh'){return}
if(!$status -or !$status.file){throw '本次请求没有返回存档路径。'}
$file=Get-Item -LiteralPath $status.file
$allowed=[IO.Path]::GetFullPath($Poe2Cfg.solvedExile.bridge.folder)
if ($file.Extension -ne '.xml' -or $file.DirectoryName -ne $allowed -or $file.LastWriteTimeUtc -lt $started) {throw '本次输出文件的路径或时间未通过核验。'}
if((Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne $status.sha256) {throw '本次输出文件的校验值不一致。'}
$prior = @(Get-SolvedExileExport -All | Where-Object { $_.FullName -ne $file.FullName -and $_.LastWriteTimeUtc -le $file.LastWriteTimeUtc })
$previous=if($prior.Count){$prior[0].FullName}else{$Poe2Cfg.solvedExile.baseline}
# 工具栏同步前已验证的原构筑优先于其他日期或其他升华的旧档。
$viewOptions=@{}
if ($status.list -eq 'toolbar' -and $status.prior) {
  $backup = Get-Item -LiteralPath $status.prior -ErrorAction Stop
  if ($backup.DirectoryName -ne (Join-Path $allowed 'Backups') -or $backup.Name -notmatch '^before-\d+\.xml$') {
    throw '同步备份位置不一致。'
  }
  $previous = $backup.FullName
  $viewOptions.SyncBackup=$previous
}
& "$PSScriptRoot\char-report.ps1" -Build $file.FullName -XmlOnly -Details:$Details
if($previous -and (Test-Path -LiteralPath $previous)){
  Write-Output '-- 与前次导出比较'
  & "$PSScriptRoot\compare-exports.ps1" -Current $file.FullName -Previous $previous
}
try { & "$PSScriptRoot\write-current.ps1" -Build $file.FullName @viewOptions }
catch { Write-Warning "XML 已保存，HTML 报告未能更新。$($_.Exception.Message)" }
