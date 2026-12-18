# PoE2 构筑顾问 · POE2 Build Advisor

已在 Solved Exile 关联角色的玩家，可以按[工具栏同步设置](poe2-build-advisor/references/01-setup.md#codex-按需更新)启用扩展 1.0.8 的直接同步。先备份当前构筑，核验角色后使用等级旁的同步按钮。各台电脑需要分别绑定和授权。

新增 [隔离模拟与双构筑对比](poe2-build-advisor/references/12-simulation.md)。可指定不同的英文主技能，比较平均伤害、耗蓝和防御面板。网页预热完成后才在断网环境中导入个人 XML。

用中文看懂《流放之路 2》的角色构筑。读取 Solved Exile 或 Path of Building 2 的 XML，核对装备、技能、天赋和抗性。配合 Codex 使用时，可以直接说 **「更新 BD，和上次比一下，先看为什么容易被围死」**。

[下载 ZIP](https://github.com/qaj701224-blip/POE2-Build-Advisor/archive/refs/heads/main.zip) · [使用说明与排查](使用说明-给人看.md) · [更新记录](CHANGELOG.md) · [技能指令](poe2-build-advisor/SKILL.md)

| 想做什么 | 需要什么 |
| --- | --- |
| 在本机检查一个角色，或比较两份 XML | Windows PowerShell 5.1 或 Windows 上的 PowerShell 7 |
| 让 Codex 结合职业、阶段、预算给建议 | 上述环境和 Codex，可单独安装技能 |
| 从已登录的 Solved Exile 按需重新导入，生成本地 HTML 报告 | 另需 Chrome、Node.js 20+ 和一次性加载本机扩展 |
| 计算天赋路线、生成 PoB 对比存档 | 另需 [PoB Community for PoE2](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases) 的 `TreeData\1_0` 数据 |

## 换电脑继续玩

使用 Codex 时先读 [SKILL.md](poe2-build-advisor/SKILL.md)。查网页优先用 Codex 内置浏览器，不接管全局桌面或系统鼠标键盘。

问攻略时可以指定主播、版本和目标，例如「只看这位主播的终局版，帮我核对首领打法」。没有合适的参考且来源不限时，顾问会优先在 YouTube、Twitch、哔哩哔哩寻找同版本、同玩法的热门主播攻略，附作者和原链接。查主播实际穿戴时，另按[核对步骤](poe2-build-advisor/references/03-improve.md#主播实装核对步骤)查看赛季角色快照。

拉取最新代码后，在新电脑重新导出角色 XML，或使用自己私下携带的原始 XML。按下方「只想试读一个文件」核对等级和装备。公开仓库只同步工具和通用攻略，个人角色不会随 Git 同步。需要自动导入时请在新电脑单独配置扩展。

双手剑骑士可直接查看 [闪电充能斩路线与换机步骤](poe2-build-advisor/references/11-knight-lightning.md)，按本地天赋树生成路线图和 PoB 对比存档。

## 第一次使用

1. 下载并解压 ZIP，或用 Git 克隆仓库。在能看到 `install.ps1` 的目录打开 PowerShell。保留整个目录，安装技能时会链接到这里。
2. 有 PoB2 XML 可以直接使用。也可以打开 [Solved Exile 的 PoE2 编辑器](https://app.solvedexile.com/poe2)，点左上角 **构筑 → 导入 → Path of Exile 2**，亲自登录授权，选择角色。
3. 确认等级和装备，在右上角选 **分享 → 更多导出选项 → 下载 .xml**。普通分享链接只代表当时的快照。

### 只想试读一个文件

把示例路径换成自己的文件路径。无需安装扩展、配置账号或执行 npm。

```powershell
$xml = "$HOME\Downloads\My Build.xml"
.\poe2-build-advisor\scripts\char-report.ps1 -Build $xml -XmlOnly -Details
```

仅安装 Codex 技能可以运行 `.\install.ps1 -InstallSkill`，然后在新会话提供本地 XML 的完整路径。只读时明确说「只分析这个文件，不刷新网页」。

### 希望以后说「更新 BD」就能同步

下面的角色名要与游戏完全一致。用上一步刚导出的 XML，替换示例中的两个值。

```powershell
.\install.ps1 -Character 'DemoHero' -Build "$HOME\Downloads\My Build.xml" -InstallSkill -WithChrome
```

1. 在已登录 Solved Exile 的 Chrome 打开 `chrome://extensions`，启用开发者模式，选择「加载已解压的扩展程序」。选择**安装脚本输出的 Chrome 目录**。其中的扩展只适用于本机。
2. 先验证连接，再核对能否定位角色。第二条命令只查找，不点击导入。

```powershell
.\poe2-build-advisor\scripts\update-bd.ps1 -Check
.\poe2-build-advisor\scripts\update-bd.ps1 -Inspect
```

3. 新开 Codex 会话说 **「更新 BD」**，也可直接运行下面的命令。请等两个临时标签页完成操作。成功后查看输出路径中的 `最新BD.html` 和新 XML。

```powershell
.\poe2-build-advisor\scripts\update-bd.ps1 -Details
```

省略 `-WithChrome` 会保留手动下载模式。省略 `-InstallSkill` 可单独使用命令行。职业显示为中文时，可在首次安装时加 `-ClassLabel '追猎者'` 这样的实际网页名称。遇到已存在的配置、升华变化或未保存的构筑，见[配置、备份与排查](使用说明-给人看.md)。

## 能力与边界

- 比较两份有效导出时会列出等级、装备槽、主技能、辅助宝石和天赋变化。XML 未提供的面板数值会缺失。网页模拟值与游戏内面板可能不同。
- 扩展接收短时本机签名请求，只操作这次新建的 Solved Exile 标签。登录、人机验证和账号授权由玩家完成。脚本不读取浏览器 Cookie、密码或剪贴板，不操作游戏、不下单、不联系卖家。
- **默认不放弃未保存的构筑。** 角色或职业不匹配、身份有歧义、校验失败、未确认导入成功时会停止。未带角色标识的 XML 仍需玩家确认来源。
- 绑定配置、快照、备份、私钥和生成的扩展只供本机使用。分享请发送本仓库链接，避免压缩整个已配置的文件夹。提交问题时请去除角色名、账号、路径和授权网址。

## 更新与验证

用 Git 安装后，在项目根目录执行 `git pull --ff-only`。如果已启用扩展且扩展源码有更新，运行 `node .\poe2-build-advisor\scripts\solved-exile\bridge.cjs install`，再去 Chrome 扩展管理页点「重新加载」。仓库不分发通用签名密钥。

```powershell
# 离线自测。测试在临时目录生成虚构角色，不会读写已绑定的配置。
.\tests\smoke.ps1
```

[开发与浏览器测试说明](使用说明-给人看.md#开发测试) · [数据源与诊断](poe2-build-advisor/references/01-setup.md)

本项目为玩家维护的非官方工具，与 Grinding Gear Games、Solved Exile 及 Path of Building 团队无隶属关系。网页改版可能影响导入，手动 XML 模式可独立使用。
