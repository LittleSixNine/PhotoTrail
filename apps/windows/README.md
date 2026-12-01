## Windows workspaces · 2026-12-02

Metadata keeps the read count, selection and batch rules together. Open a saved preset from the inspector. The rename preview shows a thumbnail beside each original and proposed name. On the map, the layer control leads the toolbar and additional commands are under ⋯.

## Import feedback · 2026-12-02

Import checks each file against its extension. The status bar shows how many photos were accepted when an import completes or is cancelled. Expand **Import details** after a failure to see the affected files.

## Windows workspace redesign · 2026-12-01

The metadata workspace shows the selected photo above its fields. A check, pencil, lock or warning identifies the state of each photo. Search and selection remain available in compact windows. The map groups location controls below the preview. The rename workspace places the active scheme beside the original and proposed names.

## Windows development build · 2026-12-01

The map sidebar can select photos by track time, fill only missing locations, and save a named favorite from a photo with a confirmed WGS-84 position. Multi-selection shows one thumbnail and a count. Rename presets now skip rules with missing fields by default. GIF, BMP, WebP, AVIF and JP2 can be imported for metadata inspection. The comparison target is Mac 0.5.20. [Windows behavior](docs/BEHAVIOR.md)

WIN-RELEASE-PREP-20261023 approval correction (2026-10-23): the user explicitly accepts all remaining listed v1 restrictions as the first-release interoperability boundary: Windows-only actions17–23,28–31,33–37,39,78–94,100–111; the listed date/timezone/regex/filter/settings subsets; structural/resource/counter limits; and no guessed legacy Windows-to-Mac conversion. Existing parameter retention and bounded actions66–71 remain unchanged. Acceptance is not a fix, full equivalence, Mac consumption, user acceptance, or a waiver of safety regressions. Production remains3e80305ad4b7fe48e0cd6b16f318f575b5bd1e59; this is documentation only. Earlier pending-decision wording is historical and superseded by this user decision.

WIN-V1-TIMING-20261023: Mac v1 actions66–71 now accept the bounded non-music photo/file/date template subset documented below. Legal unused lexical dictionaries, caseSensitive on pure insertion actions1/2/5, and an unused timeZone are retained through import, local save/reload and export. Matching actions still reject unproved case folding; unknown template tokens reject the whole preset. This is Windows validation; final Mac consumption remains PENDING. No performance optimization is included.

WIN-RELEASE-GATES-20261023: The first Windows release defers lexical action32 and transfer of runtime counter values. Ordinary name sorting is accepted as FIXED_WITH_LIMITS, without full Foundation equivalence. Presets transfer rules and parameters; counters remain local. The remaining listed v1 restrictions are accepted first-release boundaries as of2026-10-23. The unchanged portable ZIP candidate is reused; deployment, licensing, performance and remaining native/environment qualification gates are open. See [v1 scope](docs/RENAME-V1-COMPATIBILITY.md).

WIN-LAUNCH-CLOSEOUT-20261019：音乐相关功能本次Windows首发暂缓；整份方案保留但不可用，包括已禁用的音乐规则。 动作72—77和音乐专属模板token不提供；旧配置不被删改，拒绝导入／导出／冻结／执行不消费计数，已有记录仍可恢复。照片作者、版权、普通精确元数据和通用照片模板保持。

WIN-PRE-RELEASE-20261019 音乐增量：72—77复用现有模板实现设置、末尾、开头、锚点前后及位置插入，读取已导入照片的真实标签；新增必要音乐标签别名，v1明确映射同步。缺失标签保留原名并提示，不新增音频导入、音乐库或播放器。词性32与完整Foundation／Unicode等价仍未完成。详见重命名v1兼容表。

WIN-PRE-RELEASE-20261019：Esc先关闭当前窗口内展开的下拉框，再按窗口原有规则取消任务或请求关闭；元数据、日期及重命名子窗口关闭后返回打开前仍可用的控件。输入保留、关窗确认及忙碌取消保护保持。部署预检脚本只检查现有依赖与固定38文件，不代表干净机、许可证或发行资格通过。

POSTM9-R4：普通 `name` 排序只对比较键做 NFC 后按 Ordinal 排序，保留原始路径和同键输入顺序。本批三文件排名对齐固定 Mac 1970 已测结果；这不是完整 Foundation 比较等价声明，更多 Mac 向量待复核。natural、input、manual 与其他排序维持原语义。恢复记录的读取工具由窗口持有并在退出时关闭，逐文件身份／SHA／备份及独立接纳保持。

POSTM9-R3 开发：Mac v1 子集的名称筛选支持 NFC/NFD 规范等价；往返保留规则与筛选身份，自然排序使用 Windows 本地规则。详见[行为说明](docs/BEHAVIOR.md)。开发候选及未验范围以本端交付为准。

POSTM9 development: device brand/model choices use the fixed Mac catalogue; product names and metadata model codes are selectable, with custom values preserved. Flash offers eight common codes and custom input. Extended Win32 paths are used for qualified local save/restore operations. See [portable candidate requirements](docs/PORTABLE-CANDIDATE.md); deployment and redistribution gates remain open.

WIN-M8→M9：自定义重命名配对／日期与受控方案互导、会话时区、地图编辑／显式清除及共用保存范围已接线；待最终定向验证、Mac审阅及用户验收。副本保留草稿，在线许可与未验证格式仍受限。见[M8](docs/WIN-M8.md)、[M9](docs/WIN-M9.md)。下方历史保留原归属。

WIN-M7：Windows真实使用与适配开发完成，待Mac审阅／用户验收。修复最小大字号结果不可达、地图长按钮、设置Esc／焦点、辅助名称和生成显示翻译；最终同DLL13套558断言及四条原生合成路径。真实100/150DPI、读屏播报、高对比、多屏及部署未验。版本／标题仍沿WIN-M5，详见[M7说明](docs/WIN-M7.md)。以下历史保留原归属。

WIN-M6收尾r3：仅补日期边界说明按视口换行，以及重命名结果列显示翻译。最终r3 DLL实际10套417断言，14张必要原生新图；保留r2验证归属，不继承456计数。P2-01/03/04/05仍按Mac反馈限定关闭，P2-02/06补修开发完成，待Mac复审／用户验收；不是M2—M6已验收或完整Mac复刻。见[r3说明](docs/WIN-M6-CLOSEOUT-R3.md)。下方为历史节点。

WIN-M6收尾：规则卡默认收起、任务筛选两列表单、最小窗口地图工具与照片条、选中字段编辑图标对比度、具体参数错误定位已修正。最终候选独立构建，沿用0.5.10-win.m5版本标识；本轮13套实际WPF检查456断言及两条原生合成安全链分别记录，未继承旧1235计数。见[收尾说明](docs/WIN-M6-CLOSEOUT.md)。开发交付待用户验收，不代表Mac全功能等价或正式发布。

WIN-M6：同一最终生产DLL完成跨工作区累计验证与合成副本／改名恢复短链。最终开发候选沿用WIN-M5 s17二进制和版本；M6为验证交付阶段。实际范围、系统及部署未验见[最终说明](docs/WIN-M6.md)。M2—M6待用户验收，不是正式发布。

WIN-M5：独立六类设置、四步引导与七语言界面已接线；显示／启动偏好、轨迹默认值和存储摘要使用真实本端配置，语言重启生效，用户数据与机器格式保持。安全保存、来源和服务许可边界不变。见[本阶段说明](docs/WIN-M5.md)。这是开发候选，最终代理验证与用户验收分别记录。

WIN-M4：地图按固定Mac1970对齐左照片／位置／收藏／轨迹、右地图、底照片条；可调分隔和窄窗收起，原真实匹配／地区／GPX／收藏／导出入口与安全链复用。GPS直接应用登记完整一次撤销，隐藏轨迹仍匹配。见[本阶段说明](docs/WIN-M4.md)。

WIN-M3：重命名按固定Mac1970改为左规则卡／右结果，类型参数、方案库、真实步骤和执行记录恢复接入原安全链；窄窗可切换规则／结果，批读取仍保留逐文件复核。103变换、99任务设置及7条件项分别记录，不能把111目录当完整实现。见[本阶段说明](docs/WIN-M3.md)。

WIN-M2：从用户已验收的M1 r5继续，元数据字段多选进入真实操作卡，预设库与比较交换并列；M1五项P2的实现与证据按本轮归属整理。候选九套WPF检查652条断言通过；原生合成副本短链、默认/窄窗/大字号已有本端证据，不代表用户验收或Mac独立运行Windows。见[本阶段说明](docs/WIN-M2.md)。

WIN-M1：主窗口按 Mac build1970 的三工作区与两栏元数据检查器对齐；设置独立，照片操作可收起，原编辑/保存/撤销与来源保护链复用。地图、重命名及设置内部仍分阶段对齐。见[本阶段说明](docs/WIN-M1.md)。这是开发候选，不代表全量复刻或用户验收。

R10：多轨迹显隐只影响绘制，工作区恢复有效缓存与显隐；照片按当前有效 GPS/主时间生成 GPX，明确另存并回读，明确加入轨迹。无偏移/未知基准/无法无损输出时间单独跳过，生成不保存照片。

R09b：独立手填地区先冻结再明确应用，默认仅补缺项，沿原副本/备份保存。在线结果持久化D06仍BLOCKED。见[行为](docs/BEHAVIOR.md)。

R09a：离线手填收藏、GPS预览/应用分层和地图偏好；Google内容不自动存收藏。真实服务及设备定位未验。见[行为](docs/BEHAVIOR.md)。

R08b：高级序列、每目录/持续计数、配对冲突后缀和Windows v3方案；Mac仅明确映射子集，未确认计数执行拒绝重用。详见[行为](docs/BEHAVIOR.md)。

R07：比较页显示前20张，保留全部当前选择的冻结快照；精确字段／来源、磁盘与含草稿值分列。CSV导出与一次应用作用全部冻结选择，未知列忽略、无效整行跳过；重复身份、非法相对路径及结构错误整次拒绝，System时间仍不可清除。XMP分为磁盘快照与含草稿导出；导入只填CSV交换已开放XMP字段，缺失保持并提示冲突及忽略族，8MiB／64层／禁止DTD和外部实体。导出不覆盖照片、旁车、轨迹或既有目标；预览及比较不写文件。跨平台路径身份不会自动重映射。

R06b：JPEG/PNG/TIFF使用本机合法解码；DNG及既有RAW优先提取有界内嵌JPEG（其他RAW未有合法样本，HEIC预览未开放）。小／大缓存及方向1—8保留，实际内容决定解码，不扩写入资格。移除按配对组仅改运行内列表，未应用输入阻止移除；完整草稿、顺序、来源及选择可逐次撤销，来源变化／失联恢复过期快照并禁写，重新导入身份冲突拒绝重复恢复。保存／恢复／改名及导入中禁移除；退出提示涵盖已移除成员的草稿。

> 2026-10-14 · R06a递归／稳定JPG-RAW分组、可暂停准备、列表小图与地图照片条已实现，待用户验收。默认开关仅作用后续导入；成员来源和写入资格独立，现有XMP及草稿保护不变。[导入、格式与缓存支持表](docs/IMPORT-THUMBNAILS.md)。R05本地完成及后续远端补齐分别记入本端交接，不自动推定验收。

> 2026-10-14 · R05有序日期复合预设和每张照片自身跨来源复制已实现，待用户验收。五种日期控件、宽整数参数先验、全选择复核及一次撤销接通；最后已保存预设仅恢复参数，不应用。R04c已接受代理交付，旧风险保持。见[动作/类型/来源/JSON表](docs/DATE-PRESETS.md)。

> 当前 R04c 开发候选：新增21个精确EXIF数值／枚举／方向／分辨率、两个IPTC部分日期与两个原图系统时间目标，仅无旁车JPEG。Windows文件时间无损100ns，不能清除；混合保存及v2恢复属性独立核对，旧v1保持。R04b已接受Windows代理交付，R04c待用户验收；下方旧节点保留发生时状态。[类型、来源与恢复契约](docs/NUMERIC-TIME.md)。

> 当前 R04b：新增十二项精确 IPTC 文字／列表及编码保护，仅无旁车 JPEG 图内资格；未知编码设置拒绝，纯清除须剩余原始数据集字节不变。R04a 已接受代理交付，R04b 待用户验收。详见 [IPTC 支持与限制](docs/IPTC-FIELDS.md)。

> 2026-10-14 · R04a 开发候选：已有XMP列表／类型与精确来源编辑；新增无旁车JPEG的EXIF文字、设备及三组成组日期。JPEG主时间使用EXIF拍摄组合，旁车使用XMP创建时间，清除不回退其他来源。R03b已接受Windows代理交付；R04a待用户验收，旧风险保留。[字段、来源与支持表](docs/METADATA-FIELDS.md)。

## 2026-10-13 · R03b 原位备份、回读与按记录恢复

默认仍为副本。显式“原位保存（强制备份）”只开放已验证的 JPEG、JPEG／DNG 已有 XMP 旁车及独立 XMP：无旁车 JPEG 写该 JPEG，有旁车写真实 XMP并保护原图完整 SHA，独立 XMP写自身。已完整确认的新旁车可按已有 XMP处理；关系或结果未核实的来源拒绝。无旁车 RAW／DNG图内写入不开放，继续显式新旁车。Ctrl+S仍为所选副本，全库／工作区字段范围和副本保留草稿语义不变。

先选已存在的备份目录，核对冻结摘要，再执行；准备及取消不写元数据。实际被改文件先生成唯一、不覆盖的完整字节备份并回读 SHA。保存原创建／修改／访问时间、属性、文件身份及适用安全描述符；同卷暂存沿已有完整 XMP、v2日期、非目标内容、其他语言、未知命名空间、列表及 JPEG像素保护。提交前原生句柄重新核验身份／SHA；提交后独立读取真实目标和完整来源，界面接纳成功才清除本次字段，残余草稿先证明基准仍适用。同步来源计数、日期排序、重命名筛选和地图／轨迹失效，旧撤销不再适用。

阶段记录持久保存于本机 InplaceHistory；备份无自动清理。提交后取消、回读／日志／界面接纳失败保留目标、备份、记录和旧草稿，标为待核对，禁止同目标盲写、重读重绑定及改名。启动只发现记录，不自动恢复；损坏记录保守阻止变更，其他安全读取继续。保存摘要页先“核对记录摘要”，再明确接纳已知结果或“按所选记录恢复”。恢复校验备份、路径、当前身份及已知 SHA，另存当前版本，以同卷暂存和原生替换恢复，最后真实字节／元数据／属性回读并接纳来源。外部变化、失联、占位、损坏或不匹配拒绝；重复已恢复不再写入。恢复后未完成草稿仍须重新证明，不能将新 SHA套到旧草稿。

支持边界为本机已验证、普通继承权限的固定 NTFS卷。网络卷、自定义显式 ACL、硬链接、重解析点、附加 NTFS数据流、只读／加密／压缩／稀疏目标及未验证格式保守拒绝；并发 ACL变更、真实断电／磁盘耗尽未验，访问时间可能随实际读取由文件系统更新。取消在当前文件安全节点收尾，已成功文件不整批回滚，不宣称文件与日志跨文件断电原子性。EXIF GPS回退下的 XMP坐标清空继续拒绝，保留草稿；未修改 EXIF或共同回退规则。无 SDK部署、许可／NOTICE、SwiftPM／14001仍未闭合。R03a已接受Windows代理结果，非用户亲自运行或Mac独立Windows验证；R03b候选需用户验收。

> 2026-10-13 · R03a：新增明确保存摘要、全库全部待保存／当前工作区字段范围、JPEG／DNG同目录新XMP旁车。Ctrl+S保持所选副本，摘要确认后写入；副本仍保留草稿。已有旁车使用副本，原位写回留R03b。EXIF GPS回退下的坐标清空拒绝并保留草稿。[保存约定](docs/SAVE-TARGETS.md)。R02已接受代理交付，旧未验保留。

## 2026-10-13 · 来源检查器 R02

来源检查器提供常用／完整视图，按固定产品目录的11组73个参考字段及实际附加字段组织内容。默认24项可在设置中按名称或技术标签搜索、勾选、清空和恢复；视图及配置在本机持久保存，明确空配置重启仍为空。无值参考行保留，空值、混合值、缺失、未读、失败及过期快照分别标记。搜索覆盖完整已读字段，复制保留来源角色及完整技术标签。原图EXIF/IPTC、原图XMP、旁车XMP、独立XMP和重复实例分别显示；展示目录不增加可写资格，编辑入口仍限原有27项XMP。

“重新读取所选照片”在后台准备批量快照，提交前复核文件／旁车关系、照片身份、请求序号、草稿revision及未应用输入。草稿照片默认跳过，未应用输入保留；事务忙碌或恢复状态拒绝冲突刷新。取消、迟到或失败保留旧快照，失败快照标记过期。主日期仍经过date-core-v2，成功重读刷新日期排序、重命名日期筛选和地图／轨迹匹配状态。无自动轮询或监控。

列表单张与检查器所选／全库分别显示原始来源实例数量和净草稿字段数。原标签计数排除File/System、ExifTool技术信息和Composite派生值；重复来源实例各计一次，列表值数组不按元素重复计数。草稿按既有逻辑字段计，GPS组合计一项，各完整日期字段各计一项。搜索／视图／排序不改计数；未读不能当零。副本保存保留原照片会话草稿，新副本回读作为无草稿的新基准；恢复原值、完整撤销或明确清空按当前基准计算。

v2组合已获用户接受代理交付，本批R02独立候选待验收。无Swift SDK部署、运行库许可／NOTICE、Windows SwiftPM缺程序集／14001继续未闭合。Apple Photos、Apple地图、Finder标签本体沿已批准平台例外处理；其他Windows能力与原未验项不因此豁免。多照片逐字段比较留在路线图R07，本批能力行R01—R08与路线图批次编号分开记录。详见[检查器与来源约定](docs/METADATA-INSPECTOR.md)。以下历史记录保留发生时状态。

## 2026-10-13 · 历史日期精确投影 v2

Windows 日期宿主现消费固定共享投影：照片日期排序、重命名日期排序／时间边界筛选使用整数秒与纳秒，支持共享核心认可的历史日期（包括1500闰日）；原日期文字、小数长度和显式偏移保持。轨迹匹配只接受明确时区的 instant 投影；无时区、亚100ns精度或平台范围不足明确拒绝，不补UTC、不舍入、不用另一套历法。日期页五模式及字段／CSV／XMP／预设仍经原整批来源、撤销、取消和副本保护。

本批为独立开发候选，待用户验收。无Swift SDK部署、运行库许可／NOTICE、Windows SwiftPM缺程序集／14001仍未闭合，不能正式分发。旧v1完整组合保留；v1/v2及错来源组合拒绝，不自动回退。

> 当前R01b：字段、CSV、剪贴板、XMP、固定日期预设／复制和重命名日期名称消费共享核心；历史排序／匹配投影未完成，详见[行为约定](docs/BEHAVIOR.md#r01b--现有日期入口共享验证)。R01a开发组合已获用户接受Windows代理验证；R01b待验，无SDK部署／许可／SwiftPM三项未闭合。以下旧节点保留当时状态。

> 当前（2026-10-12）：本机元数据预设库与管理闭环已实现、已定向验证，待用户验收；列表保存、更新、复制、改名、确认删除、单条JSON导入导出及未保存／双实例保护见[用法与格式](docs/METADATA-PRESETS.md)。前批有序预设用户明确接受Windows代理验证，非用户亲自操作或Mac独立运行。无自动迁移或激活，旧未验保留。

> 当前：重命名方案库与五个常用模板已实现、已验证、待用户验收；支持管理、独立示例、本机恢复及JSON导入导出，方案保存不执行更名。前序多照片轨迹匹配已获用户接受Windows代理验证；旧未验与合成性能边界保持。见[方案格式与行为](docs/RENAME-SCHEMES.md)，以下旧节点保留发生时状态。

> 当前：地图新增逐照片轨迹匹配结果计算、复核及整批应用／最近一次撤销；默认保留已有有效定位，可明确仅当前轨迹或覆盖。计算和查看不写草稿，保存副本才写文件。本批已实现、已验证、待用户验收；轨迹及直接应用前序批次用户已接受Windows代理结果，旧未验保留。以下旧节点为发生时历史。

> 历史节点（2026-10-11）：元数据日期五模式、普通字段及CSV均一次“应用”到待保存草稿；预设/XMP载入只填参数。工具栏“撤销最近一次应用”恢复该批之前的完整草稿。仅显式保存副本写文件。已实现、已验证、待用户验收；轨迹批次仍待验收。以下旧节点按发生时状态保留。

> 历史节点（2026-10-11）：轨迹时间／空间调整、撤销恢复、状态持久化、地图匹配更新与GPX另存已实现、已验证、待用户验收。上一批日期缺值用户接受代理验证，旧未验保留；以下节点为历史。

> 历史节点（2026-10-11）：批量日期缺值接入已实现、已验证、待用户验收。上一批重命名用户接受Windows代理验证；旧未验及多实例限制保留。以下旧节点为历史。

> 历史节点（2026-10-11）：重命名排序／筛选／手动顺序及配对执行恢复已实现、已定向验证，待用户验收，详见末尾条目。此前设置四项用户接受Windows代理结果，本项验收通过。以下旧节点保留当时状态。

> 历史节点（2026-10-11）：元数据字号／密度、完整标签名称、照片排序记忆和地图搜索历史已实现、已定向验证，待用户验收，详见本页末尾设置条目。此前六组件跳过缺失时间已获用户接受；真实计算中取消仍仅Windows定向验证通过，用户接受及鼠标计算阶段时机未确认。以下旧节点保留当时状态。

> 2026-10-11：日期页六组件时间偏移逐张跳过确认缺失的拍摄时间并显示“缺失时间，已跳过”；其余照片继续预览，全部缺失时加入日期草稿按钮禁用。错误输入、读取失败和来源变化仍拒绝。已实现、已验证、待用户验收。

> 日期页五模式现已接入固定Swift日期文件的异步预览与受限草稿链（待用户验收）；请先按[日期宿主构建说明](DateHost/README.md)编译宿主。其他日期入口仍用原C#路径；干净部署与正式分发未完成。

> 阶段4增量：有序重命名预览、冲突冻结、成对执行/记录恢复已接入并本机验证；完整阶段验收仍未结束。

> 2026-10-10当前增量：Google可显式切换且提供地区查询预览（真实API待验）；五项手填地区共享草稿/副本保存，已验。下文早期节点保留其发生时状态。

# PhotoTrail Windows 开发原型

[行为约定](docs/BEHAVIOR.md) · [开发记录](docs/CHANGELOG.md) · [构建入口](docs/DEVELOPMENT.md)

Windows源码及公共文档的提交范围为本目录，Mac共享路径保持不变。当前阶段2本机验收通过，阶段3已接入GPX/KML/KMZ轨迹预览、时间匹配、GPS草稿与安全副本保存；完整Windows功能及不同DPI仍未完成。私人Windows日志与验证记录在私有工作区的独立windows目录保存，不进入本公开仓库。

当前为本地验证工程，尚未交付 Windows 安装包。需要 Windows 11 x64、.NET SDK 10.0.401 或兼容的 .NET 10 SDK，以及 WebView2 Runtime。

```powershell
dotnet build PhotoTrail.Windows/PhotoTrail.Windows.csproj
$env:PHOTOTRAIL_EXIFTOOL = '工具所在目录/ExifTool.exe'
dotnet run --project PhotoTrail.Windows/PhotoTrail.Windows.csproj -- '照片所在目录/sample.jpg'
```

工作目录为本文件所在的 `apps/windows`。ExifTool 必须使用完整 Windows 原生发行目录，保留随附文件；也可放入应用输出目录的 `tools/exiftool/`。开发时还可使用未纳入版本控制的 `bin/.../development-tool.json`，内容为 `{"executable":"ExifTool的绝对路径"}`。不在公开源码写入本机路径或凭据。

导入支持多选、拖入和当前层文件夹。XMP 从同名旁车优先读取，其他原始字段按来源分开显示。JPEG、XMP 可编辑27项常用XMP：作者、标题、说明、关键词、拍摄时间、国家、省/州、城市、地点、国家代码、版权、评分、标签、制造商、设备型号、镜头、镜头序列号、数字化时间、创建时间、修改时间、曝光时间、光圈、ISO、焦距、曝光补偿、曝光程序、白平衡；RAW 等图像已有同名旁车时只编辑旁车。其他格式仅读取。标题和说明只改 x-default，作者和关键词每行一项。拍摄时间格式为 `yyyy:MM:dd HH:mm:ss`，可附 `+09:00` 等时区，支持1至9位小数秒原样保留。

选择照片，勾选要改的字段并输入，点击“应用”；勾选且留空代表清除。多选的混合值不自动清除。“清空所选全部草稿”清空所选全部待保存修改；“撤销最近一次应用”仅恢复最近一批之前的完整草稿。指定已有输出文件夹，点击“保存所选草稿为副本”；同名文件拒绝覆盖，源文件始终保留，成功副本仍保留源草稿。保存逐张执行，失败不阻止其余项目；取消保留已完成的副本。退出有草稿时提示，任务进行时先取消并等待结束。

默认地图使用本地 MapLibre 6.13.0 与 OpenFreeMap 在线底图。需要网络，不需要密钥；地图支持WGS84选点／拖动预览标记／轨迹匹配预览，显式加入GPS草稿后可另存副本；不自动写入、不查询地址。Google地图渲染和地区查询预览、可恢复重命名已实现；Google真实API、完整字段与正式安装包仍待验或开发。

自动检查使用独立的新目录与派生照片：

```powershell
$env:PHOTOTRAIL_EXIFTOOL = '工具所在目录/ExifTool.exe'
$env:PHOTOTRAIL_FIXTURES = '私有样本目录/metadata-editor-g1'
$env:PHOTOTRAIL_TEST_OUTPUT = '私有验证输出目录'
dotnet run --project PhotoTrail.Windows.Tests/PhotoTrail.Windows.Tests.csproj
```

样本入口不随公开源码分发。测试覆盖保存回读、原图与像素不变、非目标字段保留、列表/语言、旁车、外部冲突、失败、取消、进程超时和地图消息边界。真实界面、系统文件对话框、批量交互及不同 DPI 的验收状态单独记录，不能以自动检查通过替代。

## 第三方组件

- MapLibre GL JS 6.13.0：BSD 3-Clause，许可证保留于 `PhotoTrail.Windows/Web/vendor/LICENSE.txt`。
- Microsoft.Web.WebView2 1.0.4258.31：NuGet 包许可证见包内资料及 Microsoft 文档；运行时独立安装。
- ExifTool：外部原生工具，遵循其随附许可；当前公开源码未捆绑二进制。
- OpenFreeMap：使用在线公开样式和图块，地图保留其样式提供的数据来源署名。

## 阶段3轨迹核心检查

源码新增GPX/KML/KMZ读取、轨迹显示和匹配预览，以及GPS副本保存；此前阶段2候选包保留原版本。无需ExifTool运行该检查：

```powershell
# 在 apps/windows 目录运行；可选用仓库自带Mac轨迹样本扩展检查。
$env:PHOTOTRAIL_TRACK_FIXTURES = '../../Packages/GpxTrackLog/Tests/GpxTrackLogTests'
dotnet run --project PhotoTrail.Windows.Tests/PhotoTrail.Windows.Tests.csproj -- --track-checks
```

有样本路径时29项，无样本路径时21项。标准XmlReader流式解析，有界输入并禁止DTD/外部实体；无时间几何保留，但不参与匹配。精确点优先、同段相邻点插值，不跨缺失时间点、不外推；跨日期变更线按最短经度方向插值。不同位置歧义不自动定位；1米门槛采用球面距离近似。KML/KMZ与图层已实现；GPS写入仅经显式草稿后另存副本，原文件保持只读。

KML/KMZ及地图消息检查：`dotnet run --project PhotoTrail.Windows.Tests/PhotoTrail.Windows.Tests.csproj -- --kml-checks`，24项通过。设置ExifTool／元数据样本／私有输出目录后运行默认检查，38项元数据回归＋18项GPS检查通过。命令行可同时提供照片和GPX/KML/KMZ文件，`--map`打开地图页；也可在地图页选择轨迹文件或拖入。匹配时间必须带Z/UTC偏移。GPS草稿和字段草稿共享“保存所选草稿为副本”及撤销入口。

后续开发记录维护于本目录docs/CHANGELOG.md；私人日志在独立private/windows目录。Mac的共享README、docs和源码保持不变。

地图预览标记可拖动；拖动转为手动位置并清除匹配海拔，仍须显式加入GPS草稿后保存副本。运行 `node PhotoTrail.Windows.Tests/map-preview-checks.cjs` 可检查网页消息与拖动预览逻辑；该检查不替代真实鼠标拖动验收。2026-10-10独立实例已完成拖动、草稿、副本保存、回读与撤销验收。

地图页提供“重载地图”：底图加载失败后可重新加载页面，保留照片、当前轨迹、GPS/字段草稿及位置预览；新页面就绪后重放图层。任务及地图初始化期间禁用重载。在线重载和样式加载失败后的恢复已实机验证；持续离线、浏览器进程退出与初始化超时恢复仍待验。

地图加载失败时原生状态栏同步提示重载。无需ExifTool可运行 `dotnet run --project PhotoTrail.Windows.Tests/PhotoTrail.Windows.Tests.csproj -- --map-checks`（25项地图消息检查）；网页检查现为12项。

地图设置页已提供Google密钥本机保存/删除，使用Windows当前用户DPAPI保护，不回显已存内容，保存后清空输入；保存不联网验证。默认仍为OpenFreeMap，可明确切换Google地图并查询地区预览；真实API仍待用户自行配置验收。密钥格式限制20至256位英文字母/数字/横线/下划线。更换电脑或Windows用户后重新输入；同用户进程仍可能解密，不能替代Google限制/配额。

Google入口使用受限本地页面，只有明确点击使用Google才解密并注入网页SDK；默认每次启动OpenFreeMap。查询当前位置由单独按钮触发，20秒超时、请求版本与坐标防止旧结果回写。结果标识Google Maps，仅当前预览，不自动写照片或日志。Google结果持久写入的许可适用性仍待核实，参见 https://developers.google.com/maps/documentation/geocoding/policies 。

手填国家、省/州、城市、区/地点与三字母国家码写XMP-photoshop Country/State/City和XMP-iptcCore Location/CountryCode，最多256字且无控制字符。原IPTC/EXIF保留；勾选留空才清除，未勾选字段不改。

重命名页沿用所选照片，规则逐行从上到下作用于主名，保留扩展名，支持前缀/后缀/替换/设名/大小写/序号。可按名称排序；即时名称预览不改文件，检查冲突/内容哈希后冻结，改规则或选择使计划失效。有草稿/未应用输入/导入后外部变动/新旁车时不执行。

执行先全部暂存再落最终名，不覆盖其他文件。已核验Windows句柄禁止外部写/移，逐步记录且更名后再核验SHA256。执行中取消/失败保留每项实际名称和执行记录；按记录恢复核验内容，恢复也生成记录，可按该记录撤销恢复。部分更名恢复前暂停元数据编辑，避免旁车暂存关系误写。最近记录在重启后回读；损坏/变化的记录或文件不强行恢复。

## 当前CSV增量

开发版新增CSV页：按元数据页当前选择导出回导格式或显示格式，一次应用读取、校验并加入草稿，再保存副本。当前27个手填XMP字段，Mac身份格式沿用但绝对路径改变后不能匹配。核心47项与真实副本8项检查通过，完整界面验收进行中。先前阶段3/4自包含候选不含CSV。

元数据页新增批量日期偏移/固定间隔序列，明确应用时计算并加入草稿。保留小数秒与固定时区，无时区不猜测；当前支持XMP拍摄时间，其他日期与夏令时转换尚未开放。

编辑草稿页可勾选字段，切到字段预设页保存JSON；载入只填编辑区，再明确加入草稿。当前替换/清除27个手填字段，复杂预设完整拒绝。

字段剪贴板页可复制所选照片一致的原值，完整验证后填入编辑区勾选字段；核对后明确加入草稿，文本框原生复制粘贴保持。当前27个手填字段，基本剪贴板/副本/撤销UI通过。

## 批量读取与启动路径

当前以32个主文件为批次复用ExifTool多文件读取，主图/旁车版本核验与逐文件失败记录保留。CLI可传文件或文件夹，文件夹只展开当前层；已有界面导入与拖入相同。300张核心22.11秒、3000张220.20秒为本机单次样本，主进程3000峰值约295MiB，不含GUI/工具子进程；完整界面压力验收继续进行。

文件名搜索不区分大小写；可筛选有/无草稿、有/无可用定位并按名称升降序。隐藏照片与草稿保留，列表显示可见数/总数/全部草稿数。任务中禁用视图变更，未应用输入须先处理。导入完成显示总用时。

重命名页可保存/载入Windows JSON规则（包含有序文字规则与排序选项）。载入只更新预览并使冻结计划失效，须重新检查冲突；文件不覆盖。当前格式与Mac规则预设不同。

地图页显示最近20条本机轨迹路径。仅成功读取后记录，重启不自动加载；明确点击重新读取才解析当前文件。同一Windows会话的多个实例合并最新历史，不丢失另一实例刚加入的路径。历史记录失败不影响会话导入。

快捷键：Ctrl+O导入照片，Ctrl+Shift+O导入当前层文件夹，Ctrl+S保存所选草稿副本，F3文件名搜索，Esc取消正在进行的任务。未应用输入须先加入草稿；文本框原生复制/粘贴/撤销不被拦截。

XMP交换页可导出一个文件的完整现有XMP包及草稿，不覆盖目标，不转换EXIF/IPTC。载入XMP只填当前27个手填字段，缺失字段不清除；其他字段/语言/GPS提示未导入。全部验证后核对编辑区并明确加入草稿。

当前手填字段扩为13项：新增版权x-default、XMP整数评分0至5/-1拒绝、标签文字。CSV/预设/剪贴板/XMP载入同步支持；版权保留其他语言。小数评分仅保持读取与未改原值，不开放写入。

批量日期可替换指定年/月/日/时/分/秒，留空保持每张照片自己的原值；非法日期整批拒绝，保留小数秒和固定时区。地图浏览器/渲染进程故障会提示重载，主浏览器退出后重新创建控件并保留照片、轨迹与草稿。

日期均匀分布使用相同小数秒/固定时区的起止，按当前选择顺序及最近整秒分配；短间隔可能重复，单张采用起点。一次应用加入草稿，保存仅创建副本。

照片预览页显示当前单选JPEG/PNG，以及DNG已有的内嵌JPEG预览，最长边512像素，保留方向；多选清空。原文件外部变化拒绝，预览关闭文件流、不改图像；DNG须含可用JPEG预览且原文件不超过64MiB，不进行RAW显影；其他RAW/HEIC预览尚未开放。

当前外观：默认跟随Windows系统；应用设置可切换浅色/深色并保存本机偏好，重启恢复；缺失配置时跟随系统。地图网页样式独立。

批量日期另支持文件名正则捕获组＋日期模板，逐项跳过不匹配/非法日期；仅设置XMP拍摄时间，一次应用加入草稿，再显式保存副本。普通捕获组可用，前后查找/反向引用不支持。

字段剪贴板页另提供GPS坐标复制/预览：单张来源、WGS-84经纬度，先选择目标再预览，地图核对后加入GPS草稿/保存副本；不包含海拔/时间/地区。未知海拔/测量时间清除旧XMP值，其他字段保持原保存范围。Mac定位剪贴板互导未验。

设备字段只写XMP-tiff:Make/Model与XMP-aux:Lens/LensSerialNumber；原EXIF设备信息保留。序列号按文字保存，前导零保留。

新增数字化时间、创建时间、修改时间（XMP）；复用拍摄时间格式与校验，各项分别勾选，批量日期只调整拍摄时间。

曝光参数新增XMP曝光时间、光圈、ISO、焦距、曝光补偿、曝光程序、白平衡。可用小数或分数，草稿转换为标准数值；ISO/程序/白平衡须为整数，范围与Mac现有约定一致。只写XMP，原EXIF曝光信息保留。当前手填27项。

## 2026-10-10 · Windows源码基线检查

当前27项手填XMP及已有批处理能力已在独立还原源码上构建检查：应用与检查工程均零警告零错误；本机启动、单照片导入、草稿、保存副本、独立回读与撤销通过。此节点保存已有源码，不新增EXIF功能、不接入共享核心；既有r5测试包不包含全部当前源码增量。完整功能、Google真实调用、多语言和其他机器仍待验或实现。

## 2026-10-11 · 设置与列表偏好

应用设置提供独立字号／行间距三档（-1、0、1，默认0）；字号相对基准±2pt，WPF换算为±8/3 DIP，行垂直padding为2／6／10、最小行高30／40／48。修改即时生效并保存本机，保留编辑、只读及键盘入口。完整标签名称默认开启；关闭仍显示来源家族，提示、辅助技术、原始字段搜索和复制保留完整名称，不改变键与保存范围。

照片列表默认文件名升序，可选择文件名、拍摄时间、导入顺序的升降序。保存有序比较器（name／captured／import及descending），未知项跳过，没有有效项回退文件名升序；同值沿用导入顺序。显示排序保留选择身份，独立于重命名的导入／名称处理顺序，不重排已冻结计划。

地图设置默认记录最近搜索：去除首尾空白，按当前语言忽略大小写去重，最近使用移到首项，最多3条。关闭隐藏并停止新增，历史保留；重开恢复。清除只删除搜索历史。应用设置恢复显示、排序与搜索开关默认值时保留历史、密钥、地图提供方和外观。点击历史仅填入查询并调整顺序，不联网；地点搜索须显式使用现有Google地图／密钥授权路径，结果仅预览。

本批已实现、已定向验证，待用户验收；真实Google在线地点查询、其他缩放比例和干净部署未验。此前六组件缺失时间跳过已获用户接受；真实DateHost计算中取消仍为Windows定向验证通过，用户接受和鼠标恰在计算阶段点击未确认。

## 2026-10-11 · 重命名处理排序、筛选与手动顺序

沿用元数据页当前选择，先点击“读取配对并刷新预览”。同目录同主名的JPG／RAW／XMP等关联文件形成逻辑组，按主照片字段排序；每组共用编号与目标主名，扩展名保留。处理选项包括导入、普通／自然文件名、拍摄／创建／修改时间、扩展名、目录、大小、设备品牌／型号、城市、评分、指定元数据标签和手动顺序。缺值升降序都最后，同值稳定；数字／日期按值，通用元数据按数字／文本类别，普通文字按字典比较。自然名称使用Windows原生能力，不承诺各系统全部Unicode排序相同。

输入筛选包括文件名／完整路径、类型、目录、设备、日期边界、GPS及标签存在／缺失。组内任一成员命中，整组参与；读取失败及照片／XMP内容错误不视为字段缺失。先完整排序，再筛选，然后连续编号并预览；日期边界包含端点，只有日期时为当日00:00:00，无时区采用中性容器比较，不推断当地时区。

左侧为可多选的处理组，拖到目标之前或空白末尾；也可输入可见插入位置（1至可见组数+1）。首次移动冻结完整顺序并切手动，块内顺序保留，筛选时只填可见槽位，隐藏位置不变；新增组追加。Alt+上／下移动，Ctrl+Z撤销最近一次顺序移动。顺序与身份仅当前会话，改名／部分执行／按记录恢复均映射实际身份。

结果查看升降序、原生表头排序及变化／不变筛选不改变处理编号、冻结内容或执行范围。拖放和移动仅处理顺序、查看全部且空闲时可用。规则、处理排序、输入筛选或所选范围变化使冻结失效，须重新检查冲突。冻结时重新读取并核验，新增配对成员、源变化、草稿及未应用输入仍拒绝；执行继续不覆盖，并保留取消／部分失败与实际文件恢复保护。最多3000逻辑组、6000物理文件，未扩展压力验证。

Windows规则JSON保留version 1及旧rules/sortByName可读，新增可选sort、descending、metadataSortTag；筛选与手动身份不写入方案。Windows当前没有Mac默认城市方案库，不新增城市旧名迁移系统。照片列表的持久排序与重命名处理顺序独立。

本批已实现、已定向验证，待用户验收；真实鼠标单组／多组／筛选隐藏槽位／末尾放下及键盘移动、撤销通过。上一批四项设置已获用户最终接受Windows代理结果；旧未验、多实例偏好限制与取消阶段未获用户接受的状态保留。全部格式、其他DPI、极大列表及干净部署未验。


## 2026-10-11 · 批量日期缺值

日期页组件替换与六组件偏移逐张跳过确认缺失时间；同值／零偏移仅计无变化，不因旧草稿启用应用。非法参数、类型及全部原选择的来源变化仍整批拒绝。已实现、已验证、待用户验收。


## 2026-10-11 · 轨迹调整与GPX另存

地图页可预览／应用轨迹时间和东西／南北偏移，撤销最近一次调整或重新读取恢复原轨迹。当前与原始快照本机保存，重启恢复；来源变化／失联拒绝匹配与叠加。另存GPX不覆盖，回读核对，不自动写照片。分段、缺失时间与高度保留，时间精度100ns；不保留源格式样式或扩展。已实现、已验证、待用户验收。

## 有序字段预设

在元数据 → 字段预设中添加并排列操作，名称与JSON保存／载入只处理预设。可从编辑区勾选输入编排，或直接添加明确清除、补空、文字／关键词动作以及多接收字段复制。载入后点击“一次应用操作链到所选草稿”；“撤销最近一次应用”恢复本批之前完整草稿，显式另存副本才写文件。文字追加每次再次生效；同值固定设置和精确关键词追加可无变化。支持27个现有字段和Mac v1文字／列表／复制子集，日期算法及未知动作完整拒绝；不承诺完整Mac互导。详情见[行为约定](docs/BEHAVIOR.md)。


R08a adds parameter rename rules, grapheme positions, bounded regex, verified sources and intermediate names. Freeze checks identity/SHA/System/ACL; no overwrite. [Limits](docs/RENAME-RULES.md).
