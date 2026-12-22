---
name: Echo Listening System
description: A content-led mobile design system where album art provides the light and interface chrome stays quiet.
colors:
  echo-accent: "#087661"
  on-accent: "#FFFFFF"
  content-tint-fallback: "#274C50"
  canvas-light: "#F3F5F6"
  surface-light: "#FFFFFF"
  raised-light: "#E6EBED"
  ink-light: "#10191E"
  muted-light: "#56636C"
  divider-light: "#DAE1E4"
  canvas-dark: "#0B1014"
  surface-dark: "#151C21"
  raised-dark: "#202A31"
  ink-dark: "#F5F8FA"
  muted-dark: "#AEBDC5"
  divider-dark: "#2A353C"
  error: "#B84B48"
  warning: "#9F6B20"
  scrim: "#07101985"
typography:
  display:
    fontFamily: "system-ui, -apple-system, BlinkMacSystemFont, PingFang SC, Roboto, Noto Sans CJK SC, Microsoft YaHei UI, sans-serif"
    fontSize: "32px"
    fontWeight: 700
    lineHeight: 1.12
    letterSpacing: "-0.02em"
  headline:
    fontFamily: "system-ui, -apple-system, BlinkMacSystemFont, PingFang SC, Roboto, Noto Sans CJK SC, Microsoft YaHei UI, sans-serif"
    fontSize: "22px"
    fontWeight: 700
    lineHeight: 1.22
    letterSpacing: "-0.35px"
  title:
    fontFamily: "system-ui, -apple-system, BlinkMacSystemFont, PingFang SC, Roboto, Noto Sans CJK SC, Microsoft YaHei UI, sans-serif"
    fontSize: "16px"
    fontWeight: 600
    lineHeight: 1.30
    letterSpacing: "-0.12px"
  body:
    fontFamily: "system-ui, -apple-system, BlinkMacSystemFont, PingFang SC, Roboto, Noto Sans CJK SC, Microsoft YaHei UI, sans-serif"
    fontSize: "15px"
    fontWeight: 400
    lineHeight: 1.45
    letterSpacing: "normal"
  label:
    fontFamily: "system-ui, -apple-system, BlinkMacSystemFont, PingFang SC, Roboto, Noto Sans CJK SC, Microsoft YaHei UI, sans-serif"
    fontSize: "13px"
    fontWeight: 600
    lineHeight: 1.25
    letterSpacing: "0.05px"
rounded:
  detail: "4px"
  control: "14px"
  surface: "16px"
  scene: "26px"
  pill: "999px"
spacing:
  xxs: "4px"
  xs: "8px"
  sm: "12px"
  md: "16px"
  lg: "24px"
  xl: "32px"
  xxl: "48px"
personalization:
  cornerStyle: ["sharp", "standard", "soft", "pill"]
  density: ["compact", "standard", "comfortable"]
  palette: ["neutral", "warm", "cool", "contrast", "amoled"]
  textScale: "0.85-1.30"
  songRowStyle: ["minimal", "standard", "detailed"]
  glassMode: ["adaptive", "light", "solid"]
  hapticLevel: ["off", "soft", "standard", "strong"]
components:
  button-primary:
    backgroundColor: "{colors.echo-accent}"
    textColor: "{colors.on-accent}"
    typography: "{typography.label}"
    rounded: "{rounded.pill}"
    padding: "12px 20px"
    height: "48px"
  button-secondary-light:
    backgroundColor: "{colors.raised-light}"
    textColor: "{colors.ink-light}"
    typography: "{typography.label}"
    rounded: "{rounded.pill}"
    padding: "12px 20px"
    height: "48px"
  button-secondary-dark:
    backgroundColor: "{colors.raised-dark}"
    textColor: "{colors.ink-dark}"
    typography: "{typography.label}"
    rounded: "{rounded.pill}"
    padding: "12px 20px"
    height: "48px"
  mini-player-light:
    backgroundColor: "{colors.surface-light}"
    textColor: "{colors.ink-light}"
    rounded: "{rounded.surface}"
    padding: "8px 12px"
    height: "72px"
  mini-player-dark:
    backgroundColor: "{colors.surface-dark}"
    textColor: "{colors.ink-dark}"
    rounded: "{rounded.surface}"
    padding: "8px 12px"
    height: "72px"
  input-light:
    backgroundColor: "{colors.raised-light}"
    textColor: "{colors.ink-light}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    padding: "12px 16px"
    height: "48px"
  input-dark:
    backgroundColor: "{colors.raised-dark}"
    textColor: "{colors.ink-dark}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    padding: "12px 16px"
    height: "48px"
---

# Design System: Echo Listening System

## 1. Overview

**Creative North Star: "Album Light, Quiet Chrome"**

Echo 像一间随身携带的安静试听室。稳定的中性壳层构成房间，专辑封面只在与当前音乐直接相连的区域成为光源。用户在白天通勤、夜间独处、弱网或离线环境中打开应用时，都应该立刻看懂当前内容与下一步操作，而不是先理解一套视觉特效。

这是一套移动端优先的产品系统，视觉变化度为 7/10，动效强度为 6/10，信息密度为 6/10。页面可以通过封面比例、留白、局部色彩与排版形成身份，但所有高频交互必须保持熟悉、稳定和快速。默认 Material 视觉被彻底隐藏，Flutter 的路由、语义、焦点、手势和无障碍基础设施继续保留。

布局使用三档结构响应，而不是简单放大手机页面。紧凑宽度小于 600dp 时采用单列、底部导航和单手可达操作；中等宽度 600-839dp 时扩大边距并允许双列内容；扩展宽度大于等于 840dp 时使用导航轨或侧栏、主从详情和双栏播放器。页面基础边距为 16dp，内容组间距为 24dp，场景级间距为 32-48dp。

可按压的控件用 82ms 收紧、250ms 回弹。普通反馈使用 160ms，组件状态切换使用 220ms，页面和播放器转场以 300ms 为基准。拖动时跟随手指，松开后按剩余距离完成转场。音频命令在手势确认时发送。启用减少动态效果后，转场即时完成，底栏保持固定。

**Key Characteristics:**

- 中性、稳定、可长期使用的应用壳层。
- 封面驱动但严格限制作用范围的内容氛围色。
- 一屏一个主要焦点，少卡片、少装饰、清楚分组。
- 48dp 起步的触控目标和适合单手操作的底部区域。
- 从 MiniPlayer 到全屏播放器、歌词和队列的空间连续性。
- 长列表、弱网、离线和大字体状态与理想状态同等精致。

## 2. Colors

固定色彩保持冷静中性，默认青绿色只用于主要操作、当前选择和焦点；专辑动态色作为内容光源存在，不能变成全局品牌色。

### Primary

- **Echo 青绿** (`echo-accent`): 默认品牌操作色。用于主要按钮、当前导航、焦点环和明确的选中状态。用户自定义主题色必须经过亮度、饱和度和对比度归一化后再进入这一角色。
- **Clean Signal** (`on-accent`): Echo 青绿 上的文字与图标。若用户主题色无法保证 4.5:1 对比度，系统必须自动选择深色或浅色前景，而不是固定使用白色。
- **Album Echo** (`content-tint-fallback`): 封面取色尚未完成或失败时的内容氛围回退色。运行时颜色来自专辑封面，并经过对比度与色度限制。

### Tertiary

- **Clear Error** (`error`): 仅用于失败、破坏性操作和需要立即处理的错误。
- **Measured Warning** (`warning`): 仅用于弱网风险、缓存或下载警告，不作为装饰色。

### Neutral

- **Day Canvas** (`canvas-light`) 与 **Night Canvas** (`canvas-dark`): 页面最底层背景。
- **Day Surface** (`surface-light`) 与 **Night Surface** (`surface-dark`): 顶栏、底栏、弹层和需要明确边界的稳定表面。
- **Day Raised** (`raised-light`) 与 **Night Raised** (`raised-dark`): 输入框、次级控件、选中分组和轻量抬升层。
- **Day Ink** (`ink-light`) 与 **Night Ink** (`ink-dark`): 主要文字与关键图标。
- **Day Muted** (`muted-light`) 与 **Night Muted** (`muted-dark`): 次级信息、时间、数量和说明文字，必须保持正文级可读对比度。
- **Day Divider** (`divider-light`) 与 **Night Divider** (`divider-dark`): 只在留白不足以表达分组时使用的细分隔。
- **Stage Scrim** (`scrim`): 模态层与封面上的对比度保护层。

**The Album Light Rule.** 首页重点专辑、媒体详情头部、MiniPlayer、全屏播放器及其歌词、队列和操作面板可以使用封面色。长列表、资料库、设置、下载和表单保持中性。

**The Quiet Chrome Rule.** 非活动界面不使用品牌色装饰。若一个颜色既不表达主要操作、当前选择、语义状态，也不来自当前音乐内容，就不应出现。

**The Contrast Before Hue Rule.** 动态取色和用户主题色必须先满足对比度，再保留原始色相。文字永远不能为了忠实封面颜色而变得难读。

## 3. Typography

**Display Font:** 系统 UI Sans，优先使用 SF Pro、PingFang SC、Roboto 与平台原生中文字体。

**Body Font:** 与 Display 相同的系统 UI Sans。

**Character:** 一套字体贯穿标题、正文、按钮和数据，通过字重、尺寸与留白形成层级。它应像成熟移动产品，而不是音乐杂志或营销页面。

### Hierarchy

- **Display** (700, 32sp, 1.12): 页面主标题、媒体详情的大标题和关键空状态标题。普通页面每屏最多一个。
- **Headline** (700, 22sp, 1.22): 区域标题、弹层标题和紧凑详情标题。
- **Title** (600, 16sp, 1.30): 歌曲、专辑、歌手、设置项和主要列表标题。
- **Body** (400, 15sp, 1.45): 说明、表单内容和正文。长说明控制在约 65-75 个拉丁字符的行宽以内。
- **Label** (600, 13sp, 1.25): 按钮、导航标签、筛选项和短状态。不使用全大写加宽字距作为装饰。
- **Metadata** (500, 12-13sp, 1.25): 时长、年份、音质、数量和辅助状态。数字启用等宽数字特性，避免播放时间跳动。

**The One Family Rule.** 产品界面只使用一套系统无衬线字体家族。不得在按钮、标签、统计或详情页中插入展示字体制造个性。

**The Scale Without Clipping Rule.** 所有布局必须在系统字体缩放 200% 时保持可操作。标题可以换行，操作不能被文字挤出屏幕，截断不能隐藏唯一信息。

## 4. Elevation

Echo 以底色、边缘和空间位置表达深度。普通列表与设置分组保持平面。重点封面、主操作、悬浮播放控件和模态层可用短投影区分层次。

### Shadow Vocabulary

- **Ambient Float** (`0 8px 24px rgba(4, 8, 12, 0.18)`): MiniPlayer、浮动菜单和短暂悬浮控件。
- **Modal Depth** (`0 18px 48px rgba(4, 8, 12, 0.28)`): 底部弹层与模态对话框，必须配合 Stage Scrim。
- **Artwork Lift** (`0 16px 40px rgba(4, 8, 12, 0.24)`): 用于全屏播放器、媒体详情和首页重点专辑的封面。普通网格缩略图保持平面。

**The Flat By Default Rule.** 如果留白、底色或位置已经能说明层级，就禁止再加阴影、描边或卡片容器。

### 三层材质

| 平面 | 组件 | 材质与边界 |
| --- | --- | --- |
| 内容层 Canvas | 页面、歌曲列表、表单、设置分组 | 使用 `EchoSurface` 或 `EchoCanvasGroup`。不透明，无背景模糊和额外阴影。 |
| 悬浮玻璃层 Floating Chrome | 导航、搜索、MiniPlayer、播放工具栏和悬浮按钮 | 共用 `EchoGlass.material`。日间与夜间的着色不透明度分别为 0.58 和 0.44，模糊半径 16，白色内高光宽 0.65dp，不透明度分别为 0.55 和 0.14。玻璃之上只绘制内容与边缘高光。 |
| 氛围弹层 Modal Sheet | 队列、歌曲操作、睡眠定时、歌词校准 | 使用 `EchoSheetSurface` 与 `EchoSheetHandle`。模糊半径 30，日间与夜间的着色不透明度分别为 0.61 和 0.58。按实际内容和系统安全区计算高度。 |

`EchoGlassHost` 统一调节质量。高对比度、减少动态效果和纯色模式优先使用不透明控件。分段选择以中性滑块和加粗正文色表示，日间滑块为白色，夜间为 20% 不透明度的白色。夜间强调色在画布、分组和 `#151C21` 上的对比度至少为 6:1。

`EchoMediaVisuals.fromPalette` 必须接收当前亮度。两个模式共享封面取样，各自计算背景和控件。夜间衬底的 HSL 明度限制在 0.08–0.22，文字保持浅色。迷你播放器以当前模式的玻璃为底，只引入少量封面色。原始封面本身不调暗。

**The Clean-room Implementation Rule.** `feature-glass-like` 及其他历史视觉实验分支不是 Echo Listening System 的代码来源。实现只能依据 `PRODUCT.md`、本文件、重构计划和 `main` 的共同业务基线独立编写；禁止复用历史分支的组件实现、主题段落、图标别名映射、页面补丁或仅做重命名的派生代码。Remix Icons 是本设计系统独立选定的图标家族，具体 glyph 必须按当前操作语义重新选择，不能沿用历史映射表。

## 5. Components

所有业务页面只使用 `Echo*` 组件与语义 token。`ThemeData` 仅作为 Flutter、第三方组件和迁移期的兼容层，不能决定最终可见轮廓。

### App Shell

- `EchoScaffold` 负责安全区、页面底色、系统栏样式、MiniPlayer 占位和响应式结构。
- `EchoTopBar` 默认左对齐标题。返回、抽屉、搜索与更多操作保持固定光学位置，不复制默认 `AppBar` 的居中标题和阴影。
- 紧凑布局提供「音乐流」「我的」和独立搜索。悬浮导航、迷你播放器和搜索均为 60dp 高，相邻间距 8dp。底栏在独立的 Stack 中收放，页面按展开高度预留固定空间，动画期间不改变列表底部留白。切换栏目后从当前列表位置重新计算收起距离。合并模式保留顶栏搜索，迷你播放器下方的列表使用相同的渐隐。中屏和宽屏有侧栏时，搜索移入侧栏。
- 收起后保留两个可直接切换的图标。曲名可用宽度不足 110dp 时保持双排。纯色、大字号或辅助导航沿用 64dp 固定导航和顶部搜索。中等和扩展宽度使用导航轨或侧栏。
- 图标统一通过 `AppIcons` 暴露。主图标族采用 Remix Icons，返回与关闭等系统动作可使用 Cupertino 图标。业务页面禁止直接使用 `Icons.*`。

### Buttons and Icon Controls

- 主要与次要按钮采用胶囊形，标准高度为 48dp。主要按钮使用 Echo 青绿，次要按钮使用 Raised Surface，危险按钮只在确认破坏性操作时使用 Clear Error。
- 图标按钮的可见图标为 22-24dp，实际触控区域不小于 48dp。列表和工具栏的普通图标按钮使用裸圆形反馈，独立悬浮按钮才使用玻璃圆球。
- 顶栏左右各一个图标时使用同级圆球。右侧多个操作共用一层玻璃胶囊，间距至少 4dp，内部不叠加独立玻璃球。胶囊中的文字操作使用圆形端部的按压反馈。队列模式选中填充和阴影成对使用。
- 按下时轻微收紧，松手后回弹。触觉由 `EchoHaptics` 按选择、控制、到位和提起四类动作发出。自动切歌和进度更新保持静默。
- 同一页面只允许一个视觉上的主要操作，不能同时出现多个同权重实心按钮。

### Media Rows and Grids

- `EchoSongRow`、`EchoAlbumTile`、`EchoArtistTile` 和 `EchoPlaylistTile` 直接排列在页面上，不默认套卡片。
- 歌曲行最小高度为 64dp，封面通常为 48dp；需要下载或多行元数据时可增长到 72dp。标题与副标题对齐封面视觉中心。
- 长列表使用轻量行背景、局部留白和必要的单条分隔，不在每一行同时使用上下边线。
- 网格封面保持内容原始比例和统一圆角。文字位于图片下方，不把标签、胶囊或装饰文字叠在封面上。
- 手机上，专辑页通过顶栏 A–Z 选择已有的首字母分组，封面网格左右留白等宽。歌曲和歌手列表在滚动时浮出当前字母，按住拖动可以跳组，静止后淡出。宽屏在内容外侧有足够空间时常驻索引。字母导航支持屏幕阅读器。

### Section and Detail Headers

- `EchoPageHeader` 提供页面标题、说明和最多一个主要操作；不在每个区域标题上方重复小号全大写眉题。
- `EchoSectionHeader` 主要由标题和必要的“查看全部”动作组成，不强制所有页面使用相同结构。
- `EchoMediaHeader` 根据专辑、歌手和歌单的内容类型选择布局。专辑强调封面与播放，歌手强调身份与热门内容，歌单强调编辑信息与连续播放。禁止把三者塞进同一个玻璃信息卡。
- 媒体详情可以使用 Album Light，但普通滚动内容在头部离场后回归稳定中性表面。

### MiniPlayer and Player Surfaces

- 悬浮迷你播放器高 60dp，固定布局高 72dp。上拉时封面、曲名和背景跟随手指，底页最多缩小 4%，遮光最高 33%。上拉 56dp 或快速甩动后松手展开，回拉可取消。
- MiniPlayer 使用圆形专辑封面，展开时平滑过渡到全屏圆角封面。进度条和拖动定位仅在全屏播放器中提供。迷你播放器只保留播放暂停和一个上下文相关的次要操作。横向切歌、点击展开和纵向展开都必须有按钮或菜单替代入口。
- 全屏播放器保留大封面、单一主播放控制、歌词与封面模式切换。播放队列默认占可用高度的 72%，拖动或点按标题可展开到 95%。
- 队列标出「已播放」「正在播放」「接下来播放」。当前歌曲的封面叠加均衡器，暂停和减少动态效果时保持静止。分组标题不占用曲目索引。保存到歌单显示文字，清空后续曲目需确认。
- 最近播放的专辑封面进入详情，右下角的圆形播放键直接按专辑顺序开播。单曲专辑以「单曲」标识。

### Sheets, Dialogs and Menus

- 底部弹层顶部标准圆角为 28dp，使用拖动把手、清楚标题和安全区。首选底部弹层处理移动端上下文操作。
- 对话框只用于不可逆确认、需要阻断的权限或关键错误。可在当前页面内完成的选择与编辑不得默认弹窗。
- 菜单、弹层和对话框必须支持键盘、焦点回收、返回键、点击遮罩关闭策略和屏幕阅读器名称。

### Inputs and Settings

- 输入框高度至少 48dp，标签位于输入框上方，帮助文本与错误文本位于下方。禁止只用 placeholder 充当标签。
- 设置页使用 `EchoSettingRow`、分段选择、内联开关和渐进披露，不使用整页相同的 `ListTile` 卡片。
- 复杂音乐库编辑按“身份、地址、认证、能力与危险操作”分组。错误显示在对应字段或分组内，不依赖瞬时 Toast。
- 滑杆、单选、开关和多选必须共享同一视觉词汇，并在大字体与屏幕阅读器下保持可操作。

### Loading, Empty, Offline and Error States

- 内容加载使用与最终布局同形的骨架，不在页面中央放置通用圆形进度指示器。
- 空状态说明为什么为空，并给出一个最相关的下一步。没有可执行动作时不制造按钮。
- 弱网和离线状态保留已有内容，使用内联状态条说明影响范围。不得用全屏错误覆盖仍然可用的本地内容。
- 错误状态提供重试、切换线路或打开设置等具体恢复路径。

## 6. Do's and Don'ts

### Do:

- **Do** 让封面成为全屏播放器、MiniPlayer 和媒体详情头部的局部光源。
- **Do** 在普通浏览、资料库、下载和设置中使用稳定中性色与清楚的信息层级。
- **Do** 用 Echo 青绿 只表达主要操作、当前选择和焦点，并保证文字对比度至少 4.5:1。
- **Do** 默认使用 4/8/12/16/24/32/48dp 间距节奏和 4/14/16/26dp 圆角规则；用户选择其它风格时由 token 统一换算，页面不出现裸数值。
- **Do** 保证主要触控目标不小于 48dp，手势提供按钮或菜单替代入口。
- **Do** 使用 160/220/300ms 动效层级，并为减少动态效果提供交叉淡化或即时切换。
- **Do** 将加载、空内容、弱网、离线、失败、禁用和部分数据作为每个页面的正式设计状态。
- **Do** 使用 Remix Icons 作为统一主图标族，通过 `AppIcons` 暴露。
- **Do** 在中等和扩展宽度使用结构性适配，包括双列、主从详情、导航轨或侧栏。

### Don't:

- **Don't** 做默认 Material 3 组件陈列页，也不接受只通过换色、圆角和阴影完成的 Material 换肤。
- **Don't** 做 Apple Music、Spotify 或 Plexamp 的直接复刻。
- **Don't** 从 `feature-glass-like` 或其他历史视觉实验分支复制、改名或机械改写实现代码。
- **Don't** 让整个应用壳层随每次切歌持续变色。
- **Don't** 把毛玻璃、渐变光球、发光阴影或大圆角卡片铺满每个页面。
- **Don't** 用装饰性动效打断高频任务，不使用需要等待的编排式页面入场。
- **Don't** 把设置、下载、缓存和长列表做成同质化 `ListTile + Divider` 或层层嵌套卡片。
- **Don't** 为了追求个性而发明陌生的返回、确认、选择、搜索和表单交互。
- **Don't** 牺牲单手操作、动态字体、弱网反馈、离线可用性和长列表性能。
- **Don't** 在业务页面直接实例化 `NavigationBar`、`AppBar`、`ListTile`、`Card`、`AlertDialog`、`FilledButton` 或通用圆形加载器来决定视觉。
- **Don't** 在每个页面和区域标题上方重复小号全大写眉题、编号标签或装饰状态点。
- **Don't** 在普通列表和滚动容器上使用实时模糊、重阴影或持续动画。
- **Don't** 只靠颜色、触觉或手势表达唯一状态与操作。
- **Don't** 让个性化绕过 token：任何新维度都必须先落进 `EchoColors`、`EchoRadii`、`EchoSpacing`、`EchoInteraction`、`EchoAppearance` 或 MediaQuery 文字缩放，再由组件消费。

## 7. Personalization

个性化是 token 的一等输入。用户的选择在 `AppTheme` 中解析成 `ThemeExtension`，组件只读取 `context.echo*`，因此任何维度都不会退化成散落的硬编码分支。所有维度的默认值都精确复现第 1–6 节描述的基线界面。

### 可调维度

| 维度 | 选项 | 影响的 token | 不可破坏的约束 |
|---|---|---|---|
| 玻璃效果 | 自动调节 / 轻量模糊 / 纯色 | `EchoAppearance.glassMode` | 高对比度及减少动态效果优先，保留用户偏好 |
| 触觉反馈 | 关闭 / 轻柔 / 标准 / 增强 | `EchoAppearance.hapticLevel` | 遵循系统能力，不申请额外振动权限 |
| 圆角风格 | 硬朗 / 标准 / 柔和 / 胶囊 | `EchoRadii.forStyle` | 语义层级不变：detail < control < surface < scene |
| 界面密度 | 紧凑 / 标准 / 宽松 | `EchoSpacing.forDensity`、`EchoInteraction.forDensity` | 触控目标始终 ≥ 48dp |
| 配色方案 | 中性灰 / 暖砂 / 墨蓝 / 高对比 / 纯黑 | `EchoNeutralPalette` → `EchoColors` | 文字 ≥ 4.5:1、控件边界 ≥ 3:1 由对比度归一化保证 |
| 文字大小 | 85%–130% | MediaQuery `TextScaler` 乘法叠加 | 与系统缩放复合，不替换平台的非线性曲线 |
| 歌曲行信息 | 精简 / 标准 / 详细 | `EchoAppearance.songRowStyle` | 播放、收藏、下载、试听状态始终可见且可朗读 |

### 个性化不变量

- **Contrast Before Choice.** 任何调色板与风格都必须先通过 `EchoColors` 的对比度归一化，再进入界面。
- **Accent Keeps Its Role.** 强调色仍然只表达主要操作、当前选择与焦点；配色方案不改变语义色。
- **Album Light Stays Local.** 封面色局限于重点专辑、媒体详情头部与播放器相关场景，壳层与歌曲列表保持中性。
- **One System Per Screen.** 同一屏内所有组件使用同一套 token，不允许某几个组件单独响应某个设置。
- **Defaults Are The Baseline.** 关闭或重置个性化后，界面必须与本文件描述的基线逐像素一致。

### 实现位置

- 词汇与内容偏好：`lib/core/design/tokens/echo_appearance.dart`
- 数值 token 工厂：`EchoRadii.forStyle`、`EchoSpacing.forDensity`、`EchoInteraction.forDensity`、`EchoNeutralPalette.forId`
- 主题装配：`lib/core/theme/app_theme.dart`、`lib/core/theme/color_scheme.dart`
- 持久化与状态：`lib/data/models/appearance_settings.dart`、`lib/providers/theme_provider.dart`
- 设置入口：`lib/features/settings/pages/theme_settings_page.dart`
