# 双手剑骑士 · 闪电充能斩

适用 PoE2 1.0。技能核心参考 [Slaydra 的练级攻略](https://mobalytics.gg/poe-2/profile/slaydra-155vo5/builds/duelist-knight-bloody-charged-slash-leveling-build) 和 [视频](https://www.youtube.com/watch?v=4ShgO57PPUw)。下文的防御路线、第四辅助孔和埋剑侍从是过渡建议。装备门槛按当前角色调整。

## 在另一台电脑接续

1. 下载 [main 分支](https://github.com/qaj701224-blip/POE2-Build-Advisor/archive/refs/heads/main.zip) 并解压，或在干净的已有仓库执行 `git pull --ff-only`。
2. 取自己的原始 XML。没有带文件时，在 [Solved Exile](https://app.solvedexile.com/poe2) 手动导入当前角色并下载 XML。核对等级和两件有辨识度的装备，避免误用旧构筑或规划存档。
3. 在含有 `install.ps1` 的根目录运行以下命令。文件路径按实际替换。只读检查无需安装扩展。

```powershell
$xml = "$HOME\Downloads\My Build.xml"
.\poe2-build-advisor\scripts\char-report.ps1 -Build $xml -XmlOnly -Details
```

也可以在 Codex 中说「只读我提供的 XML，按 references/11-knight-lightning.md 对照技能，列出已完成和下一步，不刷新网页」。精魂、抗性、耗蓝和升华二选一分支以游戏内为准。个人文件留在仓库外，勿复制扩展密钥、浏览器配置或登录信息。

## 先检查两组冲突

- **感电与元素集中**。[元素集中](https://mobalytics.gg/poe-2/database/gems/elemental-focus) 禁止所连技能施加元素异常。若要靠充能斩触发 [闪电之捷](https://mobalytics.gg/poe-2/database/gems/herald-of-thunder)，先换下它。用攻击击杀感电敌人后，后续攻击才会追加雷击。没有小怪的首领战不要依赖它。
- **勇气与盛怒**。[勇气机制](https://poe2db.tw/us/Valour) 会使获得的勇气先等量抵消已有盛怒，持有勇气时无法获得盛怒。若有 Honourbound 或 Honourbound Blade，同时又带 Rage 辅助、Bristleboar 或 Ignore Pain，先观察打稀有怪和放旗后的资源变化。别把两边满层收益一起计算。

## 技能与升华

| 位置 | 起步连法 | 按实装调整 |
| --- | --- | --- |
| Bloodied Blade | Rapid Attacks II、Rage III | 盛怒流保留。缺蓝可加 Efficiency II，易受控可加 Defensive Stance。勇气流先试撤掉 Rage III |
| Charged Slash | Lightning Attunement、Elemental Armament II、Rapid Attacks II | 第四孔可试 Ancestral Call II。[闪电同调](https://mobalytics.gg/poe-2/database/gems/lightning-attunement) 会降低冰火伤害，换前后比较同区域清怪速度 |
| Herald of Thunder | Elemental Armament II、Lightning Attunement | 先替换 Herald of Ash，检查精魂和实际触发频率 |
| War Banner | 手动放置 | 先保留已有回蓝手段。普通怪不用每群都放旗 |
| Summon Squire | 已投入埋剑天赋时可用 Earthrend、Upheaval、Galvanising Blades II | 检查附近能否维持五把埋剑，再决定是否保留相关增伤 |

等 Bloodied Blade 第二击完成、进入准备姿态，再接 [Charged Slash](https://poe2db.tw/tw/Charged_Slash) 打出连锁投射物。先比较普通怪群的清理速度，再单独测无小怪首领的持续耗蓝。击杀回蓝无法解决纯单体续航。

已有侍从和卡古兰旗时可保留。引领圣战第 1 项适合被围减伤、单一稀有或传奇敌人时增伤。第四次升华分开评估，盛怒流可考察战车，勇气流再考虑荣誉附体。已点荣誉附体时先测试，别直接洗点。[升华分支说明](https://poexile.com/builds/duelist/knight/)

## 换装顺序

1. 先核对游戏内抗性。胸甲优先基础护甲、生命、缺口最大的抗性。换掉 Bristleboar 前核算怒气上限、受击回怒、回血和符文抗性损失。
2. 戒指补生命和缺口抗性，有余量再找攻击附加闪电伤害。保留项链所需精魂和属性。鞋子兼顾移速与眩晕门槛。
3. 双手剑比较物理伤害、攻速、闪电点伤和攻击元素伤害。物理魔力偷取仅按实际造成的物理伤害评估。加攻速前先测持续耗蓝。

## 按实际天赋计算路线

需要 PoB2 的 TreeData 1_0，见 [环境配置](01-setup.md)。下列命令在临时目录创建独立文件。已点目标显示为 0 点。路线只加点，不改变原始 XML。默认方案包含可选霸体，不想转换闪避时跳过该项，勿直接照搬最终对比树。

```powershell
$out = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString()))
.\poe2-build-advisor\scripts\tree-plan.ps1 -Build $xml -Plan example-knight-lightning -OutPng "$out\route.png" -OutBuild "$out\compare.xml"
$out.FullName
```

先补 Battle-hardened 和 Tactical Retreat，再走 Flash Storm。蓝量稳定才补 Mass Hysteria，否则先补 Backup Plan。高甲胸到位后再考虑霸体和两组护甲应用于元素伤害的天赋。护甲参与计算的比例不等于最终减伤率。各段消耗以脚本输出为准。
