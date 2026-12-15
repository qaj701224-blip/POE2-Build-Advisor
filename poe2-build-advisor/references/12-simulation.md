# 隔离模拟两份 PoE2 XML

适合比较直接击中、技能消耗和面板资源。需要 Windows、Chrome、Node.js 20 以上和首次加载网页时的网络。在技能目录运行。已安装扩展依赖时可跳过 npm 命令，不需要配置 MCP 或登录。

```powershell
npm.cmd ci --prefix .\scripts\solved-exile --ignore-scripts --no-audit --no-fund
& .\scripts\simulate.ps1 -Build .\a.xml -Skill 'Charged Slash' -Inspect
& .\scripts\simulate.ps1 -Build .\a.xml -Skill 'Charged Slash' -Second .\b.xml -SecondSkill Eviscerate
& .\scripts\simulate.ps1 -Build .\b.xml -Skill Eviscerate -Second .\c.xml
```

1. 保留原始 XML。在仓库外制作副本。只接受本地 XML，最多 4 MiB。用 `-Inspect` 离线核对主组、武器组和启用的宝石。英文主技能必须是当前武器组唯一启用的同名首颗宝石。留空 SecondSkill 时沿用第一份的技能。
2. 每份 XML 使用独立的临时无头 Chrome 上下文。先用虚构角色加载 Solved Exile，禁用服务工作线程，拦截 WebSocket。切断上下文网络并拦截请求后才填写本地构筑码。只允许在此临时环境中丢弃脚本刚创建的预热样本。不接入已登录浏览器，不保存或覆盖玩家构筑。界面变化、离线加载失败或技能不符时停止。构筑和输出均只留在本机。
3. JSON 按输入顺序返回。average 为平均伤害，dps 为技能面板值，hit 为主手伤害区间，stats 为资源等侧栏数据。selected 是页面选中的分段，空数组表示未读到选项。displayedSet 缺失时不能确认网页武器组。gems 来自输入，不保证辅助生效。核对 warnings、属性、精魂和游戏内抗性。空值表示未读到。
4. 比较同一技能时只改一个条件，保持技能等级、装备、敌人和增益一致。不同技能或段落的面板不能换算为通关提升。消耗充能、连续击中、触发、偷取与实际续航需另测。不要将假设装备当成挂单。
