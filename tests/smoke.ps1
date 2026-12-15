#requires -Version 5.1
# 只复制源码，使用虚构 XML 和临时密钥。浏览器测试只加载本机模拟网页。
[CmdletBinding()]
param([switch]$Browser)
$ErrorActionPreference='Stop'
$repo = Split-Path $PSScriptRoot -Parent
$source = Join-Path $repo 'poe2-build-advisor'
$testId = 'poe2-test-' + [Guid]::NewGuid().ToString('N')
$work = Join-Path ([IO.Path]::GetTempPath()) $testId
$copy = Join-Path $work 'Test Project'
$skill = Join-Path $copy 'poe2-build-advisor'
$tools = Join-Path $skill 'scripts'
$bridge = Join-Path $tools 'solved-exile'
$out = Join-Path $work '角色 快照'
$initial = Join-Path $work 'Example (1).xml'
$utf8 = [Text.UTF8Encoding]::new($false)
$vars = @{}
foreach ($v in 'NODE_PATH','LOCALAPPDATA','CODEX_HOME','POE2_ADVISOR_TEST','PLAYWRIGHT_BROWSERS_PATH') { $vars[$v] = [Environment]::GetEnvironmentVariable($v,'Process') }
function Assert-Result($Condition, [string]$Reason) { if (!$Condition) { throw $Reason } }
function Expect-Failure([scriptblock]$Action, [string]$Pattern) {
  try { & $Action | Out-Null }
  catch { if ($_.Exception.Message -match $Pattern) { return }; throw }
  throw "未按预期拒绝输入 $Pattern"
}
$xml = @"
<PathOfBuilding2>
  <Build level="40" className="Ranger" ascendClassName="Pathfinder" mainSocketGroup="1"/>
  <Tree activeSpec="1"><Spec treeVersion="1_0" nodes="1,2"/></Tree>
  <Items activeItemSet="1"><Item id="1">Rarity: NORMAL
Training Bow
+10% to Cold Resistance
&lt;script&gt;demo&lt;/script&gt;</Item><Item id="2">Rarity: NORMAL
Training Boots</Item><ItemSet id="1"><Slot name="Weapon 1" itemId="1"/><Slot name="Boots" itemId="2"/></ItemSet></Items>
  <Skills activeSkillSet="1"><SkillSet id="1"><Skill enabled="true"><Gem nameSpec="Example" level="5"/></Skill></SkillSet></Skills>
</PathOfBuilding2>
"@
if (Test-Path -LiteralPath $work) { throw '临时目录冲突。' }
[void][IO.Directory]::CreateDirectory($work)
try {
  # 在隔离本机配置之前固定测试浏览器的安装路径，测试仍使用临时用户目录。
  if ($Browser -and !$env:PLAYWRIGHT_BROWSERS_PATH) {
    $env:PLAYWRIGHT_BROWSERS_PATH = Join-Path $env:LOCALAPPDATA 'ms-playwright'
  }
  $env:LOCALAPPDATA = Join-Path $work 'Local'
  $env:CODEX_HOME = Join-Path $work 'Codex'
  $env:POE2_ADVISOR_TEST = 'isolated'
  $env:NODE_PATH = Join-Path $source 'scripts\solved-exile\node_modules'
  [void][IO.Directory]::CreateDirectory((Join-Path $bridge 'extension'))
  Copy-Item -LiteralPath (Join-Path $repo 'install.ps1') -Destination $copy
  Copy-Item -LiteralPath (Join-Path $source 'config.example.json') -Destination $skill
  foreach($f in 'char-report','compare-exports','poe2-lib','setup-check','write-current','simulate') {
    Copy-Item -LiteralPath (Join-Path $source "scripts\$f.ps1") -Destination $tools
  }
  foreach($f in 'bridge.cjs','refresh.cjs','test-flow.cjs','test-runtime.cjs','check-export.ps1') {
    Copy-Item -LiteralPath (Join-Path $source "scripts\solved-exile\$f") -Destination $bridge
  }
  foreach ($f in 'page.js','worker.js','help.html','icon16.png','icon48.png','icon128.png') {
    Copy-Item -LiteralPath (Join-Path $source "scripts\solved-exile\extension\$f") -Destination (Join-Path $bridge 'extension')
  }
  $installer = Join-Path $copy 'install.ps1'
  $cfgFile = Join-Path $skill 'config.json'
  $read = Join-Path $tools 'char-report.ps1'
  $view = Join-Path $tools 'write-current.ps1'
  $options = @{Character='DemoHero';Build=$initial;OutputDir=$out;ClassLabel=@('追猎者');WithChrome=[bool]$Browser}
  [IO.File]::WriteAllText($initial, '<!DOCTYPE sample>' + $xml, $utf8)
  Expect-Failure { & $installer @options } 'DTD'
  [IO.File]::WriteAllText($initial,$xml.Replace('itemId="1"','itemId="7"'),$utf8)
  Expect-Failure { & $installer @options } 'SLOT'
  [IO.File]::WriteAllText($initial,$xml.Replace('<Tree ', '<Import lastCharacterHash="wrong"/><Tree '),$utf8)
  Expect-Failure { & $installer @options } 'IDENTITY'
  Assert-Result (!(Test-Path -LiteralPath $cfgFile)) '校验失败后写入了配置'
  [IO.File]::WriteAllText($initial,$xml,$utf8)
  $sim = Join-Path $tools 'simulate.ps1'
  $preview = & $sim -Build $initial -Skill Example -Second $initial -Inspect
  $pair = $preview | ConvertFrom-Json
  Assert-Result ($pair.Count -eq 2 -and $pair[0].group -eq 1 -and $pair[1].skill -eq 'Example' -and $preview -notmatch 'Training Bow|PathOfBuilding2') '模拟预检错误'
  Expect-Failure { & $sim -Build $initial -Skill Missing -Inspect } 'one active group'
  $other = Join-Path $work 'inactive.xml'
  [IO.File]::WriteAllText($other,$xml.Replace('<Skill enabled=', '<Skill set1="false" enabled='),$utf8)
  Expect-Failure { & $sim -Build $other -Skill Example -Inspect } 'one active group'
  $result = (& $read -Build $initial -XmlOnly -Details) -join [Environment]::NewLine
  Assert-Result ($result.Contains('Ranger / Pathfinder Lv40') -and $result.Contains('Training Bow')) '直接读取 XML 失败'
  Write-Output 'PASS  直接读取、拒绝 DTD、角色标识冲突和错误装备引用'
  & $installer @options | Out-Null
  $cfg = [IO.File]::ReadAllText($cfgFile) | ConvertFrom-Json
  $se = $cfg.solvedExile
  Assert-Result ($se.ascendancy -eq 'Pathfinder' -and $se.baseNames -contains 'Example' -and $se.bridge.classLabels -contains '追猎者') '解析角色或编号失败'
  Assert-Result (!$se.bridge.allowDiscardAfterBackup -and !$se.bridge.approvedTitles.Count -and $se.bridge.enabled -eq [bool]$Browser) '默认授权有误'
  Assert-Result (([IO.File]::ReadAllText($se.baseline)) -ceq $xml) '基线不一致'
  Expect-Failure { & $installer @options } 'config.json'
  Write-Output 'PASS  首次安装、默认权限、拒绝覆盖现有配置'
  $next = Join-Path $out 'DemoHero (2).xml'
  $nextXml=$xml.Replace('level="40"','level="41"').Replace('1,2','1,2,3').Replace('Training Bow','Example Bow')
  [IO.File]::WriteAllText($next,$nextXml,$utf8)
  [IO.File]::SetLastWriteTimeUtc($initial,[DateTime]::UtcNow.AddMinutes(-30))
  $info=@{source='Solved Exile';character='DemoHero';at=[DateTime]::UtcNow.ToString('o');level=41;sha256=(Get-FileHash -LiteralPath $next).Hash;stats=@{life='850';fire='34%/75%';cold='40%/75%'}}
  $info.importNotice='未计入 12345 <example>'
  $meta=[IO.Path]::ChangeExtension($next,'stats.json')
  [IO.File]::WriteAllText($meta,($info | ConvertTo-Json),$utf8)
  $result = (& $read -XmlOnly -Details) -join [Environment]::NewLine
  Assert-Result ($result.Contains('Pathfinder Lv41') -and $result.Contains('Example Bow')) '未识别最新快照'
  $diff = (& (Join-Path $tools 'compare-exports.ps1')) -join [Environment]::NewLine
  Assert-Result ($diff.Contains('41') -and $diff.Contains('Example Bow')) '差异报告失败'
  & $view | Out-Null
  $report = Join-Path $out '最新BD.html'
  $html = [IO.File]::ReadAllText($report)
  Assert-Result ($html.Contains('12345 &lt;example&gt;') -and $result.Contains('12345 <example>')) '缺失项未显示或未转义'
  Assert-Result ($html.Contains('Pathfinder') -and $html.Contains('Example Bow') -and !$html.Contains('<script>') -and $html.Contains('&lt;script&gt;')) 'HTML 内容或转义有误'
  [IO.File]::WriteAllText($next,$nextXml + ' ',$utf8)
  Expect-Failure { & $view } '校验'
  Assert-Result ([IO.File]::ReadAllText($report) -ceq $html) '校验失败后改写了报告'
  [IO.File]::WriteAllText($next,$nextXml,$utf8)
  Write-Output 'PASS  新旧快照选择、差异、报告转义与 SHA-256 校验'
  # 故意不给属性、精魂和抗性评分，两个榜单仍需保留换装核对依据。
  $items = Join-Path $work 'candidates.json'
  $weights = Join-Path $work 'weights.json'
  $mods = @('+40 to maximum Life','+10 to all Attributes','+15 to Spirit','+12% to Cold Resistance','20% reduced Attribute Requirements')
  $sample = @{name='Training Mail';req=@{lvl=30;str=50;dex=50};mods=$mods;ar=150;ev=100;es=0}
  [IO.File]::WriteAllText($items,(ConvertTo-Json -InputObject @($sample) -Depth 4),$utf8)
  [IO.File]::WriteAllText($weights,'{"weights":{"life":1}}',$utf8)
  $result = & node (Join-Path $source 'scripts\trade\rank-results.js') $items $weights 3 20 100
  Assert-Result ($LASTEXITCODE -eq 0) '候选评分失败'
  $ranked = $result | ConvertFrom-Json
  foreach ($entry in $ranked.bestAmongCheapest[0],$ranked.topByScore[0]) {
    Assert-Result ($entry.score -eq 40 -and $entry.req.dex -eq 50 -and $entry.req.str -eq 50) '评分或穿戴需求错误'
    Assert-Result (($entry.mods -join '|') -ceq ($mods -join '|') -and $entry.unscored -contains $mods[-1]) '核对所需词缀丢失'
    Assert-Result ($entry.ar -eq 150 -and $entry.ev -eq 100 -and $entry.es -eq 0) '底材防御丢失'
  }
  Write-Output 'PASS  候选排名保留属性需求、精魂、各项抗性和防御数值'
  if ($Browser) {
    & node (Join-Path $source 'scripts\solved-exile\test-simulation.cjs')
    if ($LASTEXITCODE -ne 0) { throw '计算栏提取测试失败' }
    foreach($script in 'test-runtime.cjs','test-flow.cjs') {
      & node (Join-Path $bridge $script)
      if ($LASTEXITCODE -ne 0) { throw "$script 失败" }
    }
  }
} finally {
  foreach($v in $vars.Keys) { [Environment]::SetEnvironmentVariable($v,$vars[$v],'Process') }
  $resolved = (Resolve-Path -LiteralPath $work).Path
  $expected = [IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetTempPath()) $testId))
  if ($resolved -eq $expected -and $testId -match '^poe2-test-[0-9a-f]{32}$' -and
      !((Get-Item -LiteralPath $work).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    Remove-Item -LiteralPath $resolved -Recurse -Force
  }
}
