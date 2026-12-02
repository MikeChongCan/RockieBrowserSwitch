Browser Clutch 浏览器发现与 Profile 设计
状态：草案 · 范围：一个 PR · 代码基线：main（cb8b0c5）· 作者：Claude（待 Mike 确认）
一句话：用系统 API 自动找出所有能打开网页的 App，而不是只查固定的 9 个 bundle ID。同时支持 Chromium 系和 Firefox 系的多个 Profile，让规则可以指定「浏览器 + Profile」。整个改动放在一个 PR 里完成。
1. 目标与非目标
目标
	•	自动发现已安装的浏览器，包括 Firefox 变体（Developer Edition、Nightly、Zen、Floorp、Waterfox、LibreWolf）和小众 Chromium 或 WebKit 浏览器。
	•	同一浏览器的多个安装或多个渠道只显示一次（例如 Chrome、Chrome Beta、Dev、Canary 各自独立，但同一 bundle ID 的重复安装只留一个）。
	•	排除 BrowserClutch 自己，以及非浏览器的 https 处理 App（会议、聊天工具等）。
	•	App 安装或删除后，列表自动更新。
	•	规则可以指定「浏览器 + Profile」。Chromium 系和 Firefox 系支持 Profile。
	•	旧版 config.json（version 1）不改就能继续用。
非目标
	•	不做 Safari Profile 支持（系统没有公开的启动参数或 API）。
	•	不做 Arc Space 选择。
	•	不读取或显示 Profile 里的邮箱、账号内容。只读显示名和目录名。
	•	不改 Xcode 工程或发布文件（另一个 agent 在改）。
	•	不做浏览器扩展或书签读取。
2. 现状（代码基线）
以下内容来自代码阅读，路径都在 /Volumes/Crucial/temp/202611/browser-clutch/ 下。
区域
现在怎么做
位置
浏览器发现
固定 9 个 bundle ID，用 NSWorkspace.urlForApplication(withBundleIdentifier:) 查，缓存 30 秒
Detectors.swift:25-57，BrowserDetector.known
App 选择器
扫 /Applications 等目录，跳过已知浏览器，缓存 60 秒
Detectors.swift:75-112，AppDetector.detect()
启动浏览器
有参数时用 openApplication(at:configuration:)，没有时用 workspace.open([url], withApplicationAt:)。Safari 私密窗口用 AppleScript
BrowserLauncher.swift:18-54，launchSafariPrivate 在 :67-87
私密与新窗口参数
写死在字典里，只有 Chrome、Edge、Firefox、Opera 等 8 个 bundle ID
BrowserLauncher.swift:7-15
规则模型
Codable 的 Rule，字段有 id、priority、source、domain、browser、private、new_window
RoutingConfig.swift:25-57
规则匹配
按 priority 降序，第一条命中的规则生效，没命中用 defaultBrowser
RuleEngine.swift:13-38
配置文件
~/.config/browserclutch/config.json，解码失败时返回空配置
ConfigManager.swift:25-51
设置界面
SettingsView 的 reload() 和 save()，RuleRow 里是每行一条规则
SettingsView.swift:276-348，RuleRow.swift
测试
有 Routing、RuleEngine、DomainMatch、SourceMatch 四组测试。没有任何测试覆盖发现、启动参数、配置读写或设置界面
BrowserClutchTests/
3. 功能一：动态浏览器发现
3.1 候选来源
用系统给的列表，不用固定列表：
	•	主来源：NSWorkspace.urlsForApplications(toOpen: URL("https://example.com"))。返回所有声明能处理 https 的 App。LSCopyAllHandlersForURLScheme 已弃用，不用。
	•	补充来源：同样方法跑 http:// 的 URL，取并集。
	•	元数据来源：对每个候选 App 读 Contents/Info.plist，看 CFBundleURLTypes（同时有 http 和 https）、CFBundleDocumentTypes 里是否有 public.html 或 public.xhtml、LSApplicationCategoryType。
	•	策略表（小型，手写）：只放「元数据不够用」的例子，用来补充或排除。格式见第 3.4 节。
3.2 判断一个 App 是不是浏览器
顺序
规则
结果
1
bundle ID 在「排除表」里（已知的会议、聊天工具等）
排除
2
bundle ID 在「策略表」里有明确定义
按策略表的值
3
Info.plist 有 http 和 https 的 URL type，且有 public.html 文档类型
浏览器
4
其他
不是浏览器（不显示）
判断有误差。已知风险见第 9 节。用户可以在设置里隐藏任何一个 App，隐藏列表存进配置。
3.3 去重与过滤
	•	身份：以 CFBundleIdentifier 为准。同一 bundle ID 在多个路径出现时，只留一个，优先 /Applications，然后 ~/Applications。
	•	渠道：Chrome、Chrome Beta、Dev、Canary 的 bundle ID 不同，所以各自显示。渠道名从策略表取。
	•	自己：排除 Bundle.main.bundleIdentifier。现在的 AppDetector 没做这件事（见 Bug 清单）。
	•	同名：两个 App 显示名相同时，列表后面加括号显示路径的最后一段，例如「Zen (Dev)」。
3.4 策略表（Curated Metadata）
策略表只存「补充信息」，不决定一个 App 是否存在。每一项是一个 Swift 结构体，放在新文件 BrowserCatalog.swift 里：
struct BrowserCatalogEntry {
    let bundleIdPrefix: String      // 例如 "com.google.Chrome"，前缀匹配
    let displayName: String         // 例如 "Chrome Beta"
    let family: BrowserFamily       // .chromium / .gecko / .webkitSafari / .webkitOther
    let privateFlag: String?        // 例如 "--incognito"
    let newWindowFlag: String?      // 例如 "--new-window"
    let profileDataDir: String?     // 相对 ~/Library/Application Support 的路径
    let excluded: Bool              // true 表示不是浏览器
}
策略表的初始内容见第 5 节。没有写进表的浏览器，靠 Info.plist 和引擎检测（3.5 节）得到家族和默认值。
3.5 引擎检测（没有策略表项时）
	•	Gecko（Firefox 系）：App 包里有 Contents/Resources/application.ini 或 Contents/Frameworks/XUL.framework。
	•	Chromium 系：App 包 Contents/Frameworks/ 下有名字含 Chromium Framework、Chrome Framework 或 Chrome Framework 的 framework。
	•	WebKit 其他：其他能处理 https 的情况归为这一类。
检测只读文件名和小文件，不读网络。
3.6 刷新
	•	NSWorkspace 没有「App 安装」的通知，所以用 FSEvents 监听 /Applications 和 ~/Applications，去抖 2 秒后重新扫描。
	•	菜单打开时，以及设置窗口出现时，也重新扫描一次。
	•	删掉原来 30 秒和 60 秒的缓存。扫描结果存在内存里，扫描在后台线程做。
3.7 没有参数表的浏览器（降级）
情况
行为
普通打开（没有新窗口、没有私密）
workspace.open([url], withApplicationAt:)，和现在一样
规则要求「新窗口」，但没有 newWindowFlag
照常打开，记录一条日志「不支持新窗口」，设置界面里把新窗口开关变灰
规则要求「私密」，但没有 privateFlag
设置界面里私密开关变灰，已保存的规则在启动时打开普通窗口并记录日志
规则指定了 Profile，但该浏览器没有 Profile 支持
设置界面里 Profile 选择器不显示；启动时忽略 Profile 并记录日志
用户高级设置里填了自定义参数
只在高级模式下可用，见决策 D6
4. 功能二：Profile 支持
4.1 Chromium 系 Profile 位置
每个 Chromium 系浏览器的用户数据目录里，都有一个 Local State 文件（JSON）。其中 profile.info_cache 是一个字典，键是目录名（例如 Default、Profile 1），值里有 name（显示名）。
~/Library/Application Support/Google/Chrome/Local State
~/Library/Application Support/Google/Chrome Beta/Local State
~/Library/Application Support/Microsoft Edge/Local State
~/Library/Application Support/BraveSoftware/Brave-Browser/Local State
~/Library/Application Support/Vivaldi/Local State
~/Library/Application Support/Chromium/Local State
只读 name 和目录键。不读 user_name、gaia_name 等账号字段。
4.2 Firefox 系 Profile 位置
Firefox 的 profiles.ini 是 INI 格式，每个 [ProfileN] 段里有 Name、Path、IsRelative、Default。
~/Library/Application Support/Firefox/profiles.ini            (Firefox, Developer Edition, Nightly 在各自的数据目录)
~/Library/Application Support/Zen/profiles.ini                  (Zen，确认后写入策略表)
~/Library/Application Support/LibreWolf/profiles.ini            (LibreWolf)
具体目录要在 QA 时逐个确认。每个变体的目录写进策略表的 profileDataDir。
4.3 Safari 与其他不支持的情况
	•	Safari（macOS 14 及以后）：Safari Profile 没有公开的启动参数或 API。规则里不能选 Profile，界面不显示选择器。
	•	Arc：Space 不能用命令行选择。不支持 Profile。
	•	Orion 等 WebKit 其他浏览器：除非确认有参数，否则不支持。
4.4 启动命令
家族
Profile 参数
新窗口
私密
备注
Chromium（Chrome、Edge、Brave、Vivaldi、Chromium）
--profile-directory="Profile 1"
--new-window
Chrome --incognito；Edge --inprivate；Brave --incognito；Vivaldi --incognito；Opera --private
参数通过 openApplication(at:configuration:) 传入。浏览器已经在运行时，参数会交给运行中的进程处理（见第 6 节）
Gecko（Firefox 与变体）
-P "名称" -no-remote
-new-window
-private-window
不加 -no-remote 时，浏览器已运行会忽略 -P。URL 放最后
Safari
不支持
现有行为
AppleScript（现有）
AppleScript 需要转义 URL（见 Bug 清单）
WebKit 其他（Arc、Orion 等）
不支持
默认无
默认无
普通打开
数据流：LaunchArgumentBuilder.arguments(descriptor:options:) -> [String]。这是纯函数，方便测试。
4.5 Profile 发现的时机
	•	设置窗口打开时读一次，然后每次打开设置都重读。菜单栏不读 Profile。
	•	启动规则时，如果找不到 Profile（名称或目录不存在），回退到浏览器的默认 Profile，并记录日志。
5. 策略表初始内容（建议）
Bundle ID 前缀
名称
家族
私密
新窗口
Profile 数据目录
com.google.Chrome
Chrome
chromium
--incognito
--new-window
Google/Chrome
com.google.Chrome.beta
Chrome Beta
chromium
--incognito
--new-window
Google/Chrome Beta
com.google.Chrome.dev
Chrome Dev
chromium
--incognito
--new-window
Google/Chrome Dev
com.google.Chrome.canary
Chrome Canary
chromium
--incognito
--new-window
Google/Chrome Canary
com.microsoft.edgemac（及 Beta、Dev、Canary 变体）
Edge
chromium
--inprivate
--new-window
Microsoft Edge（各渠道对应目录）
com.brave.Browser（及 Beta、Nightly）
Brave
chromium
--incognito
--new-window
BraveSoftware/Brave-Browser（各渠道对应目录）
com.vivaldi.Vivaldi
Vivaldi
chromium
--incognito
--new-window
Vivaldi
com.operasoftware.Opera
Opera
chromium
--private
--new-window
（待确认）
org.mozilla.firefox
Firefox
gecko
-private-window
-new-window
Firefox
org.mozilla.firefoxdeveloperedition
Firefox Developer Edition
gecko
-private-window
-new-window
Firefox
org.mozilla.nightly
Firefox Nightly
gecko
-private-window
-new-window
Firefox（待确认）
company.thebrowser.Browser
Arc
chromium
--incognito（待确认）
--new-window（待确认）
不支持
ai.perplexity.comet
Comet
chromium
（待确认）
（待确认）
（待确认）
com.apple.Safari
Safari
webkitSafari
AppleScript
无
不支持
上表「待确认」的项，要在 QA 时确认参数。不能确认的，保持空值，功能降级。
6. 边界情况
	•	浏览器已经在运行：Chromium 系会把参数交给运行中的进程。如果该 Profile 还没打开，浏览器会打开它。Gecko 系不加 -no-remote 时会忽略 -P。这一点要在 QA 中逐一确认。
	•	Profile 被锁：Firefox 的同一个 Profile 不能被两个进程同时打开。-no-remote 时若 Profile 已被占用，浏览器会报错。BrowserClutch 不处理这个错误，只记日志。
	•	Profile 被删除或改名：规则里保存的是目录名或 INI 的 Path。找不到时回退到默认 Profile，设置界面显示警告标记。
	•	浏览器被删除：规则指向的 bundle ID 找不到时，沿用现在的回退：用 workspace.open(url)。注意：如果 BrowserClutch 自己是默认浏览器，这会让 URL 回到自己（见 Bug 清单，要在本 PR 中修）。
	•	新窗口：Chromium 的 --new-window 在已运行时有效。Safari 私密窗口仍用 AppleScript，目前不检查 newWindow。
	•	Profile 数量：Local State 可能有很多 Profile。设置界面用菜单选择器，不用列表。
7. 数据模型变化
7.1 配置文件（JSON）
新增两个可选字段，version 从 1 改为 2。旧文件（没有这两个字段）读入后行为不变。
{
  "version": 2,
  "defaultBrowser": "com.google.Chrome.beta",
  "defaultProfile": "Profile 1",
  "rules": [
    {
      "id": "rule-1",
      "priority": 10,
      "domain": { "pattern": "*.work.example" },
      "browser": "com.google.Chrome.beta",
      "profile": "Profile 1",
      "private": false,
      "new_window": true
    }
  ]
}
7.2 Swift 类型变化（diff）
// RoutingConfig.swift
 struct RoutingConfig: Codable {
-    var version: Int = 1
+    var version: Int = 2
     var defaultBrowser: String
+    var defaultProfile: String?          // 新增，nil 表示默认 Profile
     var rules: [Rule]
 }

 struct Rule: Codable {
     var id: String
     var priority: Int
     var source: SourceMatch?
     var domain: DomainMatch?
     var browser: String
+    var profile: String?                 // 新增，nil 表示默认 Profile
     var `private`: Bool?
     var newWindow: Bool?                 // JSON key: new_window
 }

 struct LaunchOptions {
     var browser: String
+    var profile: String?
     var `private`: Bool
     var newWindow: Bool
 }

// 新文件
+enum BrowserFamily { case chromium, gecko, webkitSafari, webkitOther }
+struct BrowserDescriptor { bundleId, displayName, family, privateFlag, newWindowFlag, profileDataDir, appURL, channel }
+struct BrowserProfile: Identifiable { let id: String; let displayName: String }   // id = 目录名或 INI Name
+enum ProfileDiscovery { static func chromium(dataDir: URL) -> [BrowserProfile]; static func firefox(iniURL: URL) -> [BrowserProfile] }
+enum LaunchArgumentBuilder { static func arguments(descriptor:options:) -> [String] }
说明：BrowserDetector.known 被删除。BrowserDetector.detect() 改成调用新的 BrowserDiscovery，返回 [BrowserDescriptor]。BrowserInfo 保留给 UI 使用，由 BrowserDescriptor 转换而来。
7.3 兼容性
	•	解码时 profile、defaultProfile 缺失视为 nil。
	•	解码时 version 为 1 或 2 都接受。
	•	写入时：第一次通过新设置界面保存时，先把旧文件复制为 config.json.v1.bak，然后写 version 2。
	•	版本号不认识（大于 2）时，不覆盖文件，只记日志，并使用默认配置运行。这样可以避免误删。
8. 界面变化
	•	SettingsView：浏览器列表改用 BrowserDescriptor。每个 App 后面显示渠道名和家族。新增「隐藏此 App」开关。新增「默认 Profile」选择器（仅当默认浏览器支持 Profile 时显示）。
	•	RuleRow：在浏览器选择器后面加 Profile 选择器。选项是「默认」加上从 ProfileDiscovery 得到的列表。如果浏览器不支持 Profile，这个选择器不显示。如果已保存的 Profile 找不到，显示黄色警告文字「Profile 不存在，将用默认」。
	•	私密和新窗口开关：如果浏览器没有对应参数，开关变灰，并显示一行说明。
	•	RuleItem 的 id：现在每次都是新的 UUID()。这次一起改为保留已有的 id，避免选择器错位。
	•	MenuBarView：快速切换默认浏览器时，同时清空 defaultProfile。改为调用 ConfigManager.save，而不是直接写文件。
9. 风险
风险
影响
对策
非浏览器 App 声明了 https，被误判为浏览器
列表里有无关 App
排除表 + 策略表 + 用户隐藏开关；QA 时检查常见的会议 App
Chromium 参数在已运行时失效
规则打开了错误的 Profile
QA 矩阵逐项确认（第 10 节）；失败时在设置中显示说明
Firefox 不加 -no-remote 时忽略 -P
Profile 不生效
所有 Gecko 规则都带 -no-remote；确认 default Profile 不会冲突
Profile 文件格式变化
读不到 Profile
解析失败时返回空列表，不报错；菜单里只显示「默认」
Local State 含账号信息
隐私
只读 name 和目录键；日志里不打印整个文件
FSEvents 在频繁安装时抖动
CPU 占用
2 秒去抖，扫描在后台线程
App 沙盒限制
读取 ~/Library/Application Support/... 失败
待确认：本次阅读没有查看 entitlements。实现前先确认。若有沙盒，需要 user-selected 目录权限
策略表过期
新浏览器参数错误
参数表放在一个文件里，方便更新；降级路径仍然可用
10. 测试计划
10.1 单元测试（BrowserClutchTests）
测试文件（新或改）
覆盖内容
RoutingConfigTests.swift（改）
version 1 文件解码；version 2 带 profile 解码；round trip 保留 profile；未知 version 的处理
RuleEngineTests.swift（改）
LaunchOptions.profile 从规则传递；没有规则时用 defaultProfile
BrowserDiscoveryTests.swift（新）
用注入的候选列表和 Info.plist 字典测试：排除自己；去重；渠道分开；非浏览器被排除；策略表优先；引擎检测（Gecko、Chromium）
ProfileDiscoveryTests.swift（新）
用字符串形式的 Local State 和 profiles.ini 作为夹具，测试：正常解析；缺失字段；空文件；损坏的 JSON；相对和绝对路径
LaunchArgumentBuilderTests.swift（新）
每个家族的参数表：Chromium 的 --profile-directory；Gecko 的 -P … -no-remote；没有参数的浏览器降级；私密和新窗口组合
ConfigManagerTests.swift（新）
保存 v2；备份旧文件；未知 version 不覆盖；解码失败时的行为
所有新测试都用纯函数或注入依赖，不访问真实的 ~/Library。
10.2 手工 QA（在远程 Mac 上）
按 Mike 的规则，GUI 类 QA 不在 Mike 的 MacBook Pro 上做。使用 cat-mac-mini-2 或 pika 上的 Debug 构建。
步骤
预期
1. 安装 Chrome、Chrome Beta、Edge、Firefox、Firefox Developer Edition、Zen（如有）
设置里每个 App 只出现一次，渠道名正确
2. 在 Chrome Beta 里建 Profile「工作」和「个人」
设置里 Profile 下拉框显示两个名字
3. 规则：域名 *.work.example → Chrome Beta / 工作
打开链接，进入「工作」Profile 的窗口
4. 同样规则，Chrome Beta 已经在运行
记录结果。如果错误，按第 6 节降级处理，并在 PR 中说明
5. 规则：→ Firefox / 指定 Profile，Firefox 已经在运行
使用 -no-remote 时开新实例，指定 Profile 打开
6. 删除一个 Profile 目录，再打开规则
回退到默认 Profile，设置界面显示警告
7. 规则选择 Safari
Profile 选择器不显示
8. 从 /Applications 删掉 Zen，不重启
几秒内列表更新
9. 安装一个会议类 App（它声明了 https）
不出现在浏览器列表里
10. 用旧版 config.json 启动
行为不变；保存后生成 config.json.v1.bak
11. 把 BrowserClutch 设为默认浏览器，删除规则里的浏览器
不产生循环（不会重复打开 BrowserClutch）
11. 既有 Bug（读代码时发现）
标「本 PR」的会改到相关代码，顺手修。其他只记录，不在本 PR 内处理。
编号
问题
位置
处理
B1
浏览器不存在时调用 workspace.open(url)，如果 BrowserClutch 是默认浏览器，会循环
BrowserLauncher.swift:21-24, :50
本 PR：找不到时报错并记录，不再回传 URL
B2
设置保存时丢掉 domain.exact、source.bundleId、source.pattern；contains 被改成 glob
SettingsView.swift:280-287, :325-335
本 PR：保留所有字段
B3
配置解码失败时返回空配置，MenuBarView 会把它写回文件
ConfigManager.swift:33-36，MenuBarView.swift:59-66
本 PR：解码失败不覆盖文件，先备份
B4
重复规则检查不比较 private 和 newWindow
SettingsView.swift:315-317
本 PR：加入比较
B5
sorted 不稳定，同优先级顺序不确定
RuleEngine.swift:10
本 PR：加次级排序键（配置中的顺序）
B6
AppDetector 不排除 BrowserClutch 自己
Detectors.swift:75-112
本 PR：统一由 BrowserDiscovery 处理
B7
Apple App 过滤条件要求 bundle ID 和名字同时以 com.apple. 开头，几乎不生效
Detectors.swift:97
本 PR：合并到新的排除逻辑
B8
Safari 私密窗口的 URL 拼进 AppleScript 时没有转义，URL 含引号会失败
BrowserLauncher.swift:75
本 PR：转义
B9
每个 URL 都以 info 级别写入 debug.log，没有轮转
AppDelegate.swift:131-133，Logger.swift:37-38
另开 PR
B10
URL(string:) 解析失败时丢弃链接
AppDelegate.swift:103-107
另开 PR
B11
来源 App 是「最近激活的 App」，不是发送链接的 App
AppDelegate.swift:65-91
另开 PR（需要新方案）
B12
域名匹配只看 host，通配符转换只转义 . 和 *
RoutingConfig.swift:145-160
另开 PR
B13
RoutingConfig.version 解码后不检查
RoutingConfig.swift
本 PR：用于第 7.3 节的版本判断
B14
Chrome Canary 和 Firefox Developer Edition 有参数但不在已知列表中，用户选不到；Comet 没有参数
BrowserLauncher.swift:7-15，Detectors.swift:25-35
本 PR：由策略表解决
12. 决策列表
以下是建议的决定，每条都有理由。Mike 确认后再开始编码。按 CLAUDE.md，困难的决定应交给 fable 子 agent 复核；本草案尚未做这一步。
编号
决定
理由
D1
候选来源用 NSWorkspace.urlsForApplications(toOpen:)，不用 LSCopyAllHandlersForURLScheme
后者已弃用；前者是公开的 AppKit API
D2
策略表只存元数据，不决定 App 是否存在
新浏览器不需要改代码就能出现。策略表过期时，功能降级而不是消失
D3
身份以 bundle ID 为准；渠道分开显示
Chrome Beta 和 Chrome 是两个 App，Profile 目录也不同
D4
Profile 用新的可选字段 profile，不把 browser 改成对象
旧文件可以直接读入，不需要迁移
D5
Safari 不支持 Profile
没有公开的启动方式
D6
自定义启动参数只作为高级选项，默认关闭
减少误配置；大多数用户只需要策略表里的参数
D7
Gecko 规则默认加 -no-remote
没有它，-P 在已运行时无效。代价是可能开出第二个实例，QA 中确认
D8
FSEvents 监听安装目录，取代固定缓存
NSWorkspace 没有安装通知；2 秒去抖足够
D9
配置 version 升到 2，但 1 仍可读
保证旧用户不需要任何操作
D10
既有 Bug 中标「本 PR」的 B1 至 B8、B13、B14 一起修
这些代码与本次改动直接相邻，分开修成本更高
13. 工作量估计与交付
	•	一个 PR，目标分支 main。PR 说明中写明 D1 至 D10 的决定。
	•	改动文件：Detectors.swift、BrowserLauncher.swift、RoutingConfig.swift、RuleEngine.swift、ConfigManager.swift、AppDelegate.swift、SettingsView.swift、RuleRow.swift、MenuBarView.swift。新增：BrowserCatalog.swift、BrowserDiscovery.swift、ProfileDiscovery.swift、LaunchArgumentBuilder.swift 及对应测试。
	•	不改 Xcode 工程文件。新源文件需要加入工程，这一步由另一个正在改工程文件的 agent 协调，或在合并时处理。
	•	合并前必须通过 BrowserClutchTests，并完成第 10.2 节的手工 QA。
14. 待 Mike 确认的问题
	1	确认 D1 至 D10。
	2	是否接受「会议类 App 可能误判」这一风险，并用隐藏开关处理？
	3	Zen、Floorp、Waterfox、LibreWolf 的 Profile 目录，需要在 QA 机器上确认后再写入策略表。
	4	App 是否启用了沙盒？这决定读取 Profile 目录是否需要额外权限。
