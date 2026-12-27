## 0.2.17

- 写出紧凑日期时，重复字段和被周序年覆盖的月、日不再挤占后续数字。补齐 `Réunion Time` 首行解析，用 JDK 独立枚举时区名；关系结束标记与声明的 ASCII 大小写可不同。
- 时区名称只消费 Java 实际匹配的前缀；修正公元纪元交界处的周序年、紧凑负周年的符号宽度，以及 1582 年 10 月周序字段与日序字段的优先级。
- 统一拒绝孤立的 UTF-16 代理码，避免在 UTF-8 传输时被替换。稀疏行支持带引号的整数索引及索引和值之间的单个逗号，同时继续拒绝重复索引、缺值和冗余逗号。
- 日期数字字段不再把合法的指数误作后缀。稀疏日期省略时保留 epoch 0；`yyyy-ww` 等无法无损表示该值的模式可用 `write_sparse` 写回，密集写出会报 `Invalid`。特征 CSV 的数值写出也检查词元长度。
- 写出日期时按列保留时区上下文，修复 `yyyy-MM-dd z` 下连续写回 `1900-01-02 EAT` 和 `1900-01-02 EET` 时丢失 2,572 秒时间差的问题。密集、稀疏、流式和嵌套写出共用此检查。
- 以实际解析的周日期判定两位年份的世纪，保留紧凑日期中带空格的一位年。复用模式和特征计划时对显式日期格式执行令牌长度限制。
- 时区换算和 Java long 范围检查在转换为 Double 前完成，避免远年份二次舍入和边界越界误收。
- 按 Weka 的严格日历规则检查最终数值时区（−13:00 至 +14:00）。重复小时字段不再掩盖非法的 `k`、`h`。
- 修正周序日期跨公元纪元时的有效范围和写回纪元；按 `Y`、`y` 的先后次序确定年份，核对年内日序和月内周字段。
- 样本方差接近下溢边界时采用精确有理数舍入，区分零与最小正浮点数。增加日期和数值回归用例，公共接口与依赖不变。

## 0.2.16

- 修复相邻日期和时间字段的宽度计算，前导空格或制表符不再挤占下一字段的数字。例如 `yyyyMMdd` 下的 `2024 112` 表示 1 月 12 日，而非 11 月 2 日。
- 修复数值及日期列在大数相消时的均值误差。先精确累加，再一次舍入，保留微小余量和负数下溢时的零符号。样本方差继续独立使用归一化算法。
- 补充密集、稀疏、流式往返、舍入边界和输入排列回归，扩展 Weka 日期与精确有理数对照。公共接口与依赖不变。

## 0.2.15

- 修复极端方差计算依赖较新 BigInt 接口导致的 RC1 编译失败；CI 加入最低版本编译、测试和统计对照。
- 修复长十进制数没有指数时被拒绝、带负指数时溢出却被读成零的问题。密集值、稀疏值、实例权重和属性权重统一按实际数值处理。
- 头部预算恰好用到 CR 时，流式读取等待下一字符或 EOF 再确认行尾；超限的 CRLF 不再暴露模式或写入外部属性权重树。
- 增加有符号溢出、长尾舍入、分块和异常后状态回归，并用 Weka 双向核对。公共接口与依赖不变。

## 0.2.14

- 修复引号外 ASCII 控制空白让缺失值变成普通文本的问题，保留引号内数据和 CR/LF 行界。行末实例权重紧邻密集末值或稀疏右括号时不再误报多余列。
- 修复部分历史日期能读入却无法校验、统计、编码或写出的问题。对含秒级偏移的时区及省略秒的毫秒模式，使用可精确回读的表示；短年写法会改变世纪时，尝试完整年份。不能无损表示的数据仍报错。
- 增加整表、单字节流式、统计、特征和双向 Weka 回归。公共接口和依赖不变。

## 0.2.13

- 按读取器和嵌套列路径保留命名时区，修复 CST、IST 跨行消歧；数字偏移只接受 ASCII，匹配 Weka 时区前空白规则。
- 通过可选的 `weights=` 参数独立保留属性权重及嵌套列权重；没有接收器时拒绝隐式丢弃非默认权重。Weka 对照直接核验每一层的属性权重。
- 密集行、稀疏项、类别与权重支持水平空白分隔；接受带加号和全角数字的合法索引，继续拒绝冗余逗号、越界和乱序。
- 复用特征计划时重新校验原模式，避免更严格的词元限制在验证与 CSV 导出中失效。

## 0.2.12

- 区分引号内转义与未引用的字面反斜杠；增量读取保留带引号的单字符物理续行，密集记录接受 TAB 分隔。Weka 对照按原始字节传递换行。
- 拼接时按来源分别解析并隔离文本与嵌套关系字典。切片保留片外定义的首值；整表稀疏写出预检回填后的预算。
- 校验规范化输出的词元长度，统一流式行尾预算。单列 CSV 缺失写为引号空字段；编码拒绝非有限数，外部日期矩阵在导出前检查可表示性。
- 在样本方差接近 Double 上界时使用精确整数判定，增加 68 组独立对照。澄清日期写出保留时间戳优先于强制 UTC。
- 升级验证工具链及 CI 到 `moonc 1.0.0-rc3+59b6157b9`；五个纯私有字段结构改为不透明类型，保留构造器和公开方法签名。

## 0.2.11 — 2026-12-15

- 将本地与 CI 验证工具链更新为官方 MoonBit 1.0.0-rc2（`moonc 1.0.0-rc2+ca74ebe6d` / `moon 0.1.20261207`），CI 对编译器实际版本做精确断言。
- 将 README 快速开始和差分/Weka/日期验证驱动的可执行包配置改为 `pkgtype(kind: "executable")`，移除 RC2 严格警告检查拒绝的弃用语法。
- 流式解析在扫描前设置实际物理行号；按原始 UTF-16 单元限制头部，正确处理分块 CRLF 与没有末尾换行的 `@data`。
- 修复稀疏关系默认值回填时共享可变子记录的问题。全量解析、显式回填和写出均在复制前检查新增子树的行数和单元格预算。
- 稀疏写出保留关系子记录中的未解析字典引用；普通子记录仍用原有表示。新增 Weka 对照，核验流式记录在字典回填前直接转写的结果。
- 增加行列定位、跨块头部边界和嵌套关系回归，纠正 README 对未知转义的说明；公开 API 不变。

## 0.2.10 — 2026-12-07

- 随源码及 MoonCakes 包完整保留 OpenJDK 17.0.2 对应 CLDR v39 的 Unicode 版权、许可和 Terms of Use；新增组件归属声明，明确区分 CLDR 名称与 IANA 数值规则。
- 两个内嵌名称表及规则生成器增加归属与分发说明；模块许可表达式改为 `Apache-2.0 AND Unicode-DFS-2016`，项目独立实现仍为 Apache-2.0。
- 新增离线许可门禁及负向自测，CI 检查完整历史声明和归属链接；真实分发 ZIP 也可独立校验。保留原始数据、公开 API、统计修复和格式功能。

## 0.2.9 — 2026-12-05

- 修复大偏移小差值数据的样本方差错误（两项 `1e16`、`1e16+2` 由错误的 4 修正为 2），同时消除常数列均值漂移及伪方差。
- 数值和日期摘要改用中心平移、缩放、补偿求和及校正双遍计算，避免最终方差有限时中间平方和先溢出；显式拒绝非有限观测值，保留真实最终溢出报错。
- 增加精确有理数统计 oracle，独立验证 550 组数值／日期／缺失值／权重／排列／量级边界。新增固定回归与读写集成测试，不改变公开 API。
- 四个后端均执行测试、示例及统计 oracle；补上原 CI 仅构建但未运行测试的 wasm 分支。算法与精度边界见 `docs/statistics.md`。

## 0.2.8 — 2026-11-27

- 升级至 `moonc 1.0.0-rc1+3c0520448` / `moon 0.1.20261126`，同步最低工具链要求、中文安装说明与当前发布版本。
- CI 固定官方 RC1 工具链，新增实际编译器版本断言，保留四后端检查/构建及测试、示例和独立 Weka/LIAC 互操作验证。
- 不改变公开 API 或 ARFF 格式兼容范围；保留现有日期模式、地区和时区边界说明。

## 0.2.7 — 2026-11-26

- 更正 README 与兼容矩阵中的当前发布版本及安装示例，使之指向 0.2.7；0.2.7 不包含新的格式语义变更，保留 0.2.6 的日期修复与其兼容边界。

## 0.2.6 — 2026-11-26

- 修复 Weka 严格日期语义：`Y`、`D` 与 `W/F` 的组合此前可能被错误接受，且年内日序未检查年周首周约束；增加字段排列差分用例，Java 17 / Weka 3.8.6 对照扩展至 2,901 个日期探针。
- 更新中文 README 与兼容矩阵，使版本状态、示例安装版本及日期支持边界与实际交付一致。

## [Unreleased]

- Match strict Weka calendar selection when week-of-year supersedes an implicit month while still validating explicit week-of-month fields; reject AD-era dates whose selected week resolves into BC. Add exact Weka regression cases and reduce 1,600 seeded 1969 formatter-to-parser comparisons to zero differences.

- Match Weka week-year precedence when `Y`/`w` resolves a date: lower-priority month and day fields no longer spuriously reject a valid week date; lock this behavior with Weka-derived regression cases.
- Expand the independent Java 17 / Weka 3.8.6 date oracle to 2,858 deterministic field-order and accept/reject/epoch probes.

- Align mixed 12/24-hour and day-of-year/day-of-month resolution with Weka 3.8.6 pattern-order semantics; expand independent date/calendar field-order probes.

- Extend Gregorian date conversion through Java Date signed-long millisecond boundaries using 64-bit day arithmetic while retaining Weka-compatible IEEE-754 storage and Java saturation at Long.MAX_VALUE.
- Expand the independent Java 17 / Weka date oracle to 2,677 parse/epoch probes including AD/BC, Java long millisecond boundaries, and pairwise calendar-field ordering patterns; pin exact formatter outputs at Long.MIN_VALUE, adjacent Double values, and the saturating positive endpoint.

- Match Weka inclusive exact IEEE-754 millisecond endpoints (`-2^53` and `2^53`) for date parsing and formatting; add strict Java 17/Weka 3.8.6 boundary and valid-pattern probes.
- Clarify strict date parsing and quoted-token escape behavior against Weka 3.8.6; record only verified compatibility boundaries.

## 0.2.4 — 2026-11-26

- Correct release-state references in the README and compatibility matrix: 0.2.3 is published; preserve the explicitly documented remaining Weka compatibility limits.

## 0.2.3 — 2026-11-26

- Match strict Weka timezone normalization across 618 English names and historical/modern transitions; compare all 31500 broad date, clock, boundary and repeated-zone probes against Java 17.0.2 / Weka 3.8.6. Pin CI to the exact Java oracle runtime and add regression cases for historical offsets, transition gaps, explicit daylight labels, and rejected overlaps.

- Correct Gregorian cutover week-field validation to match Weka strict parsing for W/F selectors and explicit weekdays; ensure date formatting rejects text that cannot be parsed back without timestamp loss.
- Replace the prior non-empty-only cutover assertion with exact W/F field outputs, strict-parser acceptance/rejection, and public formatter losslessness checks.
- Expand the independent Java 17 / Weka 3.8.6 date oracle to 1,400 deterministic accept/reject and epoch probes, including W/F combinations with and without explicit day/weekday fields.

- Match SimpleDateFormat minimum-width semantics for repeated numeric date fields and variable-width standalone numeric fields; add fixed-width adjacent parsing regressions.
- Expand independent Weka 3.8.6 coverage to 159 source inputs, 159 Weka-written inputs, and 636 dense/sparse exports; derive written-input expectations by reparsing Weka’s actual serialized text.
- Match Weka numeric parsing for NaN/missing, infinities and weights, Java floating suffixes, hexadecimal floats, surrounding whitespace, and exponent overflow/underflow.
- Match Java SimpleDateFormat's rolling 80-year interpretation for two-digit `y`/`Y` values, comparing the complete candidate instant against the pivot boundary.
- Freeze the pivot at Reader/StreamReader creation so one data set cannot change interpretation while streaming.
- Resolve Weka sparse String/Relational dictionary-index-zero references during full parsing; preserve explicit unresolved references in immediate streaming callbacks and add a public post-stream resolver that returns copied rows after later dictionary values are known.
- Match Weka 24-hour `H`/`k` and repeated-field precedence; add exact IEEE-754 bit regressions for hexadecimal normal/subnormal boundaries and decimal edge values.
- Document remaining compatibility limits against the 159-case independent Weka matrix.
- Extend Java date-pattern handling with week/calendar field defaults, suffix parsing, repeated zone fields, English timezone names and exact-millisecond range checks; add Weka probes for these semantics.
- Extend the independent Weka matrix to 187 input fixtures, 187 Weka-written inputs and 748 dense/sparse exports. Remaining locale/zone edge cases and lenient normalization are still explicit gaps.

## 0.2.2 — 2026-11-25

- Update the pinned MoonBit toolchain to moonc 0.10.22 and migrate sources/interfaces to its current formatter and generated API format.
- Add regression coverage for date overflow rejection, leap-year day-of-year bounds, Gregorian cutover, and dense/sparse/stream reader paths.
- Keep the complete Weka compatibility gaps explicit; this maintenance release does not claim full format compatibility.

## 0.2.1 — 2026-11-16

- Expand Date patterns with English month and weekday names, day-of-year, AM/PM, and 12/24-hour fields; reject inconsistent calendar fields.
- Accept both full and abbreviated English date names independently of output width, parse variable-width numbers before text fields, and reject ambiguous mixed-clock patterns.
- Run Weka date interoperability checks with an explicit English Java locale and add bidirectional fixtures for the expanded patterns.
- Clarify that complete Weka ARFF and date-semantic compatibility remains the project goal; publish exact supported and unsupported date fields.
- Add a compatibility matrix with observable completion criteria for outstanding date and other format semantics; keep those gaps within the project goal.

## 0.2.0 — 2026-11-13

- Add Date attributes and UTC epoch-millisecond values, numeric Java date patterns and GregorianCalendar cutover behavior; reject invalid dates and lossy date output.
- Add nested Relational schemas and values, empty/missing distinction, shared depth/attribute/row/cell limits and schema-aware dense/sparse output.
- Add finite instance weights to dense/sparse and nested records; transformations deep-copy relations and preserve weights.
- Add bounded chunk-fed StreamReader, strict incremental UTF-8 decoding, synchronous row callbacks and immediate StreamWriter sinks; failures are terminal.
- Add real Weka 3.8.6 Java full/incremental and bidirectional semantic tests; retain LIAC-ARFF regression coverage. Add streaming and multi-instance workflows and CI reproduction.
- Breaking change: programmatically constructed Record requires weight (normally 1.0). Public enums add Date/Relational variants. Feature encoding rejects non-unit weights to prevent silent loss. Profiles remain explicitly unweighted.

## 0.1.0

- Initial typed dense/sparse ARFF interchange with finite numbers, explicit missing values and source diagnostics.
- Bounded input, decoded tokens, expanded cells, feature matrices and output accumulation.
- Independent schema snapshots, projection, slicing, simultaneous rename, nominal recode and explicit domain union.
- Numeric/nominal/text profiles; declared-domain feature plans, masked encoding, strict decoding and CSV dictionaries.
- Three runnable workflows, adversarial regression tests and LIAC-ARFF differential checks.
