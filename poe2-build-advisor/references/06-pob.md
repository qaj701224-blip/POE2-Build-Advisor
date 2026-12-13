# 06 PoB 相关

## 导入 / 刷新角色
先看 01-setup.md。PoB2 的 Character Import 依次导入 Passive Tree and Jewels、Items and Skills，再保存。安装目录下的 poe_api_response.json 是最近一次请求，可能是角色列表。若 PoB 无法识别新底子或新技能，用 API 单独核对，不能把模拟的缺失项当成玩家没有装备。

## 版本和新技能支持：`pob-status.ps1`
```powershell
& '<skill>\scripts\pob-status.ps1'                          # 技能列表取自角色 API 数据
& '<skill>\scripts\pob-status.ps1' -Skills 'Skill A','Skill B'
```
输出本地版本、正式版、beta 版、开发版自正式版以来的新提交，以及玩家每个技能和辅助在 本地 / beta / dev 里有没有数据。
- **beta 有、本地没有**：让玩家在 PoB 的 Options 勾选 "Opt-in to weekly beta test builds"，再点 Check for Update（beta 每周推送一次）。
- **只有 dev 有**：等下一次 beta 或正式版。这期间 PoB 算不出这些技能的伤害，伤害判断只能靠对照和机制，要和玩家说明。

## PoB 数值的坑
- **抗性**：Configuration 页的 "Elemental Resistance penalty" 默认是终局 -60%（PoE2 1.0：第一章 0、第二章 -10、第三章 -20、第四章 -30、第五章 -40、第六章 -50、终局 -60）。剧情阶段的玩家看 PoB 会以为缺抗。判断以游戏面板为准；需要的话让玩家把这项改成当前章节。
- 新技能不支持时，DPS 显示为 0 是正常的。
- 存档里的 PlayerStat（力量、敏捷、智力、需求、生命、抗性）来自导入时，玩家之后换装就过时了。

## 对比存档
tree-plan.ps1 -OutBuild 写新文件并保留原有树，追加 Plan 树。Compare 选 Plan 观察新节点。武器组与升华调整仅供参考，不会自动洗点。
