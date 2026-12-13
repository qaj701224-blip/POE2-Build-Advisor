# 角色快照和本机设置

## Codex 按需更新

首次绑定从仓库根目录运行 `.\install.ps1`，参数见 [快速开始](../../README.md)。只读 XML 无需创建配置。没有启用扩展时，只分析指定文件或已登记的本地快照，注明导出时间。

- 本机用户说「更新 BD」「刷新角色」「看最新 BD」时，若 config.json 的 solvedExile.bridge.enabled 是 true，先在技能根目录执行 `& .\scripts\update-bd.ps1 -Details` 一次。它用已登录的普通 Chrome，且只给扩展发本次本机签名请求。用户要求只看本地、指定某份文件或只咨询理论时不触发。
- 成功会显示本次 XML 路径、时间、网页读数和与上次快照的对比。读取有校验的同名 .stats.json，区分网页模拟值、装备固定词缀和游戏内实际面板。XML 相同可能是游戏状态未变化，不能把改动数当作判断本次网络请求是否成功的唯一证据。
- 错误信息会包含失败阶段，不能把旧文件当成最新。遇到验证码、授权过期、覆盖提示、联赛或角色不一致，保留原文件并说明具体原因。默认保留未保存更改。仅在用户已明确授权、allowDiscardAfterBackup 为 true 且 approvedTitles 包含完整标题时，才允许扩展在完成本地 XML 备份、读回校验及弹窗标题核对后放弃该临时副本。不得放弃其他构筑、保存到云端、覆盖已存档内容或发布。需要备用分析时再执行 `& .\scripts\char-report.ps1 -Details`，说明这是已有快照。不要重试限流。
- 测试连接用 `& .\scripts\update-bd.ps1 -Check`，只查找角色用 `& .\scripts\update-bd.ps1 -Inspect`。安装、更新与停用说明在仓库根目录的 [使用说明](../../使用说明-给人看.md)。依赖 Node.js、Windows PowerShell 及 Chrome，无需在常用浏览器开启调试，不读浏览器配置。Playwright 只用于独立匿名网页和测试。
- 客户端代码位于 scripts/solved-exile。bridge.cjs install 生成本机签名密钥和安装目录，扩展源代码在 extension。扩展只接受本机固定来源、签名和时效均正确的请求，标签页范围仅 app.solvedexile.com 的 PoE2 编辑器。本机随更新生成「最新BD.html」。需要重新渲染时在技能根目录执行 `& .\scripts\write-current.ps1` 即可，无需再次操作浏览器。生成的本机扩展和密钥都不能作为公开包发布。请勿输出本机私钥或账号信息。

## 1. Solved Exile 优先

在 https://app.solvedexile.com/poe2 使用 Builds → Import → Path of Exile 2 → 选当前角色。网页登录和人机验证仅由用户在正常浏览器完成。GGG 的授权主机是 www.pathofexile.com。不要让浏览器脚本完成验证，不能复制凭据。不得将重新下载旧 BD 说成游戏同步。

- 用户下载文件时，Share → More export options → Download .xml。不要选游戏内规划文件 .build。脚本在运行时查找名称、职业、升华、等级及装备符合配置的 XML。浏览器重复下载的编号也支持。若名字或存放目录不同，先显式读取并核对，再更新配置。确认变更后才改角色绑定。只凭职业与等级无法证明身份。
- 用户主动发来分享网址时，在技能根目录执行 `node .\scripts\solved-exile\export.cjs '<网址>' '<新的绝对路径.xml>'`。仅打开公开网页，独立、匿名、启用沙盒。出现登录、人机验证或服务限制时停止。仅凭快照链接无法获取之后的游戏变化。公开库的永久网址也取决于作者更新。在新文件上执行 `& .\scripts\char-report.ps1 -Build '<路径>' -XmlOnly -Details`。核对为本人的实装后再登记名称。对照 BD 不进入个人目录。
- 收到 Copy build code 的文本时存成本地 UTF-8 文本文件，同一命令第一参数换成文本文件绝对路径，在本机解压。不要读取未明确提供的剪贴板。
- 不上传数据，不把账号信息或授权 URL 放进配置。没有新文件或链接时注明本地快照日期、来源和限制。

## 对照上一次下载

在技能根目录运行 `& .\scripts\compare-exports.ps1`。默认比较最近两份有效导出。只有一份时，尝试与 solvedExile.baseline 指定的已核对本地副本比较。也可使用 -Current 和 -Previous 指定两个文件。脚本只读本机数据，检查等级、主技能、装备槽、技能组和天赋。网站 XML 可能没有角色唯一标识，遇到重名构筑要核对装备。文件相同不代表完成了一次游戏同步。

## 2. 配置与预检

- 扩展 1.0.5 起，只有玩家明确允许后才在本机设置 `solvedExile.bridge.allowImportNotice` 为 `true`。它允许在已导入但部分内容未计入的结果框中点唯一的「确定」，将提示文本（最多 1500 个字符）写入本地统计与 HTML。必须说明缺失项，不能把未计入的天赋当作玩家未点。默认只处理既有的单项 22820 提示。保存、覆盖和其他确认仍由原有规则处理。

- config.json 的 solvedExile.folders 是允许的本机直接目录数组，baseNames 是确定的文件名数组，不带扩展名和编号。baseClass、ascendancy、minLevel 用于防止串档。默认选择时间最新的有效候选，等级下降时停止。数据库变更或角色改名需要重核。个人资料请留在本机，外发时只分享公开仓库链接。
- league 必须是交易联赛英文名，ninjaLeague 可覆盖网址代号，profile 是 scripts/profiles 下的文件名（不含 .json）。pobDir 指向 PoB2 安装目录，buildsDir 指向备用存档目录，build 是备用文件名。未指定时只接受唯一存档。
- `& .\scripts\setup-check.ps1` 检查本地依赖，-Online 另检查 GitHub。PowerShell 5.1 或 7 可运行本地报告，Node.js 20+ 用于本地评分及链接导出，后者额外需要 Chrome 和 scripts/solved-exile 下的 playwright-core（缺失时在该目录执行 `npm ci --ignore-scripts --no-audit --no-fund`）。不要关闭沙盒或批量解锁脚本。

## 3. PoB2 备份

PoB2 0.25.0 的 TreeData/1_0 供天赋计算。角色快照用 Import/Export Build → Character Import → Passive Tree and Jewels，再 Items and Skills，最后 Save。便携版一般放在安装目录的 Builds。角色列表会覆盖共享的 poe_api_response.json。读原始导入用 `& .\scripts\char-report.ps1 -ApiOnly -Details`，只读 XML 用 -XmlOnly，-Act 3 仅用于核对第三章惩罚估计。不同来源不混算。PoB 良好的导入状态仍可能遗漏新装备或技能；存档若没有 PlayerStat 则面板未知。

## 4. 排查

没有匹配的下载时，在已确认的 Solved Exile 基线和配置中的 PoB 后备存档里选择修改时间较新的一份，并提示只是历史数据，缺少 PoB 不影响单独 XML 读取。公开网页、个人登录和游戏数据刷新是三个不同步骤。遇到 Verify you are human 停止自动化，保留现有本地数据。没有权限的市集网页只给未核实的搜索链接。
