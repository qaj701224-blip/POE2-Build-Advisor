#requires -Version 5.1
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Build,
  [Parameter(Mandatory)][string]$Skill,
  [string]$Second,
  [string]$SecondSkill,
  [switch]$Inspect
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\poe2-lib.ps1"

function Read-SimulationInput([string]$File,[string]$Name) {
  $item=Get-Item -LiteralPath $File
  if ($item.Length -gt 4MB -or $item.Extension -ne '.xml') {throw 'Expected a local XML up to 4 MiB.'}
  $doc=Read-Poe2Xml ([IO.File]::ReadAllText($item.FullName))
  $root=$doc.PathOfBuilding2
  $set=Get-Poe2ActiveSet $root.Skills 'SkillSet' 'activeSkillSet'
  $gear=Get-Poe2ActiveSet $root.Items 'ItemSet' 'activeItemSet'
  if (!$set -or !$gear) {throw 'Missing active skill or item set'}
  $weapon=if ($gear.weaponSet) {[int]$gear.weaponSet} else {1}
  $all=@($set.SelectNodes('Skill'))
  $found=@(for ($i=0;$i -lt $all.Count;$i++) {
    $g=$all[$i]
    $gem=$g.SelectSingleNode('Gem')
    if ($gem -and $gem.nameSpec -ceq $Name -and $gem.enabled -ne 'false' -and
        $g.enabled -ne 'false' -and $g.GetAttribute("set$weapon") -ne 'false') {$i}
  })
  if ($found.Count -ne 1) {throw "Expected one active group for $Name in weapon set $weapon."}
  $root.Build.SetAttribute('mainSocketGroup',[string]($found[0]+1))
  foreach ($e in @($doc.SelectNodes('/PathOfBuilding2/*[not(self::Build or self::Items or self::Tree or self::Skills or self::Config or self::Calcs)] | //Notes | //Build/* | //comment()'))) {
    [void]$e.ParentNode.RemoveChild($e)
  }
  foreach ($e in $doc.SelectNodes('//*[@*]')) {
    foreach ($key in 'accountName','characterName','characterId','account','notes','author','itemPbURL','label','title') { $e.RemoveAttribute($key) }
  }
  foreach ($e in $doc.SelectNodes('//Item/text()')) {
    $e.Value=$e.Value -replace '(?im)^[ \t]*(Unique ID|Account|Note|Source):[^\r\n]*',''
  }
  $result=[ordered]@{level=[int]$root.Build.level;ascendancy=$root.Build.ascendClassName;weaponSet=$weapon;skill=$Name;group=$found[0]+1
    gems=@($all[$found[0]].SelectNodes('Gem') | Where-Object {$_.enabled -ne 'false'} | ForEach-Object {"$($_.nameSpec) $($_.level)"})}
  if (!$Inspect) {$result.xml=$doc.OuterXml}
  return $result
}
if ($SecondSkill -and !$Second) {throw 'SecondSkill requires Second'}
$data=@(Read-SimulationInput $Build $Skill)
if ($Second) {
  if (!$SecondSkill) {$SecondSkill=$Skill}
  $data+=@(Read-SimulationInput $Second $SecondSkill)
}
$json=ConvertTo-Json -InputObject $data -Depth 5 -Compress
if ($Inspect) {return $json}
# Keep private XML out of argv, logs and temporary files.
[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)) | & node "$PSScriptRoot\solved-exile\simulate.cjs"
if ($LASTEXITCODE) {throw 'Isolated calculation failed. No online fallback.'}
