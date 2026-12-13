# 09 文件格式

所有 JSON 用 UTF-8 保存。路径都相对于 Skill 根目录（`poe2-build-advisor\`）。

## config.json（根目录）
```json
{
  "league": "Conquerors of Wraeclast",
  "build": "MyChar.xml",
  "profile": "mychar",
  "pobDir": "",
  "buildsDir": "",
  "ninjaLeague": ""
}
```
`pobDir` 和 `buildsDir` 留空表示自动识别（见 `01-setup.md`）。`ninjaLeague` 留空时由 `league` 推出 poe.ninja 的联赛代号（小写去空格，例如 `conquerorsofwraeclast`）；硬核 / SSF 联赛对不上时，在 poe.ninja 页面选好联赛，从网址里抄。

## 评分标准 `scripts/profiles/<名字>.json`
- `weights`：权重。单位是"1 分 = 1 点最大生命的价值"。
- `why`：每个权重的理由（给玩家看）。
- 能用的键（`trade/rank-results.js` 识别的词缀）：

| 键 | 对应词缀 | 键 | 对应词缀 |
|---|---|---|---|
| life | +# to maximum Life | mana | +# to maximum Mana |
| es / ev / ar | 底子的能量护盾 / 闪避 / 护甲（首饰上的固定值也算） | spirit | +# to Spirit |
| str / dex / int | 属性（含双属性、全属性） | ms | #% increased Movement Speed |
| eleRes | 火 / 冰 / 电抗（全抗 ×3） | chaosRes | 混沌抗性 |
| regen | 每秒生命回复 | manaRegen | 魔力回复速度 % |
| lifeOnKill / manaOnKill | 每杀一个怪回血 / 回蓝 | lifeLeech / manaLeech | 物理攻击伤害偷取 % |
| stun | 晕眩门槛 | ailmentDur | 减少异常状态持续时间 % |
| skillLevel | +# 所有某类技能等级 | addedPhys / addedEle | 附加物理 / 元素伤害（取平均值） |
| attackSpeed | 攻击速度 % | critChance / critDamage | 暴击率 / 暴击伤害 % |
| physDmg | 物理伤害 %（武器局部） | spellDamage | 法术伤害 % |
| poisonMag | 中毒幅度 % | rarity | 物品稀有度（一般给 0） |

没识别的词缀会出现在结果的 `unscored` 里。要识别新词缀，就在 `rank-results.js` 的 `rules` 里加正则。

## 市集预设 `scripts/trade-presets/<名字>.json`
```json
{
  "name": "说明",
  "category": "armour.boots",
  "maxLevel": 55, "maxStr": 90, "maxDex": 85, "maxInt": 55,
  "status": "instant",
  "and":   [ { "stat": "#% increased Movement Speed", "min": 25 } ],
  "count": [ { "min": 1, "stats": [ { "stat": "...", "min": 20 } ] } ],
  "weight": { "min": 250, "stats": [ { "stat": "# to maximum Life", "w": 1 }, { "stat": "# Life Regeneration per second", "kind": "explicit", "w": 3 } ] },
  "not":   [ { "stat": "..." } ],
  "price": { "max": 5 },
  "verified": "核对日期、件数、分数范围"
}
```
- `status`：`instant`（只看能直接购买的）/ `instant_or_online` / `online` / `any`
- `stat` 写词缀原文（`trade-link.ps1 -FindStat '关键词'` 查），或者直接写 `"id"`；`kind` 可以指定 explicit / implicit / pseudo，默认优先用汇总的 pseudo。
- `price`：剧情阶段别写。`currency` 写了就只匹配该通货标价的挂单。
- 部位代号 `category`：
  - 防具：`armour.helmet` `armour.chest` `armour.gloves` `armour.boots` `armour.shield` `armour.buckler` `armour.focus` `armour.quiver`
  - 首饰：`accessory.amulet` `accessory.ring` `accessory.belt`；珠宝：`jewel`
  - 武器：`weapon.dagger` `weapon.claw` `weapon.onesword` `weapon.twosword` `weapon.oneaxe` `weapon.twoaxe` `weapon.onemace` `weapon.twomace` `weapon.spear` `weapon.flail` `weapon.sceptre` `weapon.wand` `weapon.staff` `weapon.warstaff` `weapon.bow` `weapon.crossbow` `weapon.talisman`
  - 药剂 / 护符：`flask` `flask.charm`

## 天赋规划 `scripts/plans/<名字>.json`
```json
{
  "title": "图片标题",
  "source": "依据：poe.ninja ……（日期）",
  "build": "（可选）存档文件名，不写用 config.json",
  "baseLevel": 52,
  "phases": { "A": "现在就点", "B": "换成能量护盾装备后再点" },
  "steps": [ { "id": 53150, "phase": "A", "zh": "中文说明", "en": "English note", "top": "19/22" } ],
  "wsNames": { "1": "武器组1用途", "2": "武器组2用途" },
  "weaponSets": [ { "id": 31755, "ws": 1, "zh": "...", "en": "...", "top": "19/22" } ],
  "ascendancy": { "name": "Assassin", "remove": [42596, 22050], "alternatives": [19530, 11312], "zh": "理由", "en": "reason", "altTop": { "19530": "9/22 ..." } }
}
```
`weaponSets` 和 `ascendancy` 可以不写。

## 玩家档案 `my-build.md`（根目录）
模板：`templates/my-build.template.md`。
