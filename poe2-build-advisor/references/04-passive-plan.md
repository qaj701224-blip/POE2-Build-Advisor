# 04 天赋规划：路径、PoB 对比存档、路线图

## 1. 写规划文件 `scripts/plans/<名字>.json`

目标大点从 `ninja-compare.ps1` 的 B 段挑（高采用率、距离近）。**B 段要来自同阶段的对照组**（`03-improve.md` 第 2 步，用 `ninja-url.ps1` 的同阶段链接抽样），不要拿榜首的天赋。

**只规划这个阶段用得上的点**：剧情阶段一般只排接下来 10~15 点（大约到下一章能拿到的点数）；更远的路线可以单独做一份"长期路线"，图上用不同阶段标出来，并告诉玩家那是以后的事。格式见 `09-formats.md`，可参考 `plans/example-assassin-viper-strike.json`：
- `steps`：按顺序的目标大点（节点编号 id、阶段 phase A/B、中文说明 zh、英文说明 en、对照组采用率 top，例如 "19/22"）
  - A = 现在就点；B = 换了某类装备之后再点（例如加能量护盾的点，要等换成能量护盾底子）
- `weaponSets`：武器组的目标点（ws 1 或 2）
- `ascendancy`：建议洗掉的升华点 `remove` 和替代选择 `alternatives`
- `phases`、`wsNames`：图上显示的文字

节点编号怎么找：ninja-compare 的输出第一列就是编号；也可以在天赋树缓存里按名字查（`Get-Poe2Tree` 之后 `$tree.nodes.Values | ? name -eq 'Honed Blade'`）。

## 2. 生成

```powershell
& '<skill>\scripts\tree-plan.ps1' -Plan <名字>                                  # 先看每步路径和点数
& '<skill>\scripts\tree-plan.ps1' -Plan <名字> -OutBuild '<Builds 文件夹>\<玩家>-plan.xml'   # PoB 对比存档
& '<skill>\scripts\tree-plan.ps1' -Plan <名字> -OutPng '<输出路径>\route.png'               # 全图路线图
& '<skill>\scripts\tree-plan.ps1' -Plan <名字> -OutPng '<输出路径>\step2.png' -ZoomStep 2  # 第 2 步放大图
```
- 主天赋路径只从主树出发。规划器目前只支持 1_0 与两组武器。缺少同阶段样本时选与实际痛点对应的近点。
- 对比 XML 和 PNG 必须用新文件名。对比文件复制原来的树、武器组和备注，并仅追加主天赋方案。不要把模拟文件当作下一次实装快照。
- 用 Markdown 绝对路径展示路线图。
- **路线图**：位置和游戏里一致（起点、长连线都对得上）。金色是已点主天赋，橙 / 绿是武器组，蓝 = 现在点，紫 = 换装后点，虚线 = 武器组以后的路，右侧有加点顺序和升华建议。
- 游戏显示中文时，提示框标题括号里有英文名，和图上的名字一致，让玩家悬停核对。

## 4. 玩家找不到 / 点错

- 他截图的点不对 → 在天赋树缓存里按英文名找到那个点，画放大图：`-ZoomStep N -MarkBad <他点的那个节点编号> -MarkBadText1 "你刚才看的：<名字>" -MarkBadText2 "不在计划里，别点"`。
- 放大图会自动把"这一步接在哪个已点节点上"也框进来。

## 5. 注意

- 规划基于存档导入时的天赋。玩家之后在游戏里多点的点不在图上，必要时让他重新导入 PoB。
- 洗点要金币，这里只规划"只加不洗"；需要洗的（例如升华）单独列出，等玩家决定。
