# MoonARFF

MoonARFF 是用 MoonBit 实现的 ARFF 格式库，供数据接入服务、Weka 工作流和多实例学习工具使用。它支持密集与稀疏记录、日期、嵌套关系、属性与实例权重和分块 UTF-8 读写。运行时不依赖 Java、Python 或 Weka。

本源码版本为 0.2.17。修复历史时区写回、稀疏日期默认值、重复小时字段、跨纪元周序日期解析和极小样本方差舍入问题。公共接口不变。

**最终目标是完整兼容 Weka ARFF 格式，包括日期格式及其他必要语义。** 当前版本按可核验的兼容矩阵逐步交付，让 MoonBit 程序保留模式、缺失值、日期时间戳、关系值和权重，再交给下游处理；尚未覆盖的格式语义仍在目标内。列变换、统计和特征编码是辅助功能。英文时区名称解析使用 Java 17.0.2/tzdb 2021e 历史规则，并由 628 个名称、32,629 个独立 Weka 日期/转换/重复字段探针交叉核验；该矩阵不等于所有格式和 locale 的穷尽证明。当前覆盖、已知边界与验收方法见 [格式兼容矩阵](docs/compatibility.md)。

## 安装与快速开始

推荐使用 `moonc 1.0.0-rc3+59b6157b9`（`moon 0.1.20261218`）。CI 主流程固定该工具链并断言实际 `moonc -v` 输出；另设兼容性任务，用库的最低支持版本 `moonc 1.0.0-rc1` 执行全目标检查、JS 测试和统计对照。检查与构建覆盖 wasm-gc、wasm、js、native；测试、统计独立对照及示例在 wasm-gc、wasm、js、Linux native 执行。Windows native 还需要本机 C 工具链，不能仅凭 MoonBit 安装保证可运行。

以下命令安装指定发布版。如注册表尚未提供该源码版本，可在检出目录直接运行下文五个示例，或用 `moon work init` 将本库和消费模块加入同一工作区。

```sh
moon new arff_consumer
cd arff_consumer
moon add Han-Wentao/moonarff@0.2.17
```

使用上述 RC3 默认模板时，将 `cmd/main/moon.pkg` 的内容替换为：

```moonbit
import { "Han-Wentao/moonarff" @arff }

pkgtype(kind: "executable")
```

将 `cmd/main/main.mbt` 替换为：

```moonbit
fn main {
  let source = "@relation events\n@attribute day date 'yyyy-MM-dd'\n@attribute state {ok,bad}\n@data\n2024-02-29,ok,{2.5}\n?,bad\n"
  let data = @arff.parse(source) catch { _ => panic() }
  assert_eq(data.rows[0].weight, 2.5) catch { _ => panic() }
  let encoded = @arff.write_sparse(data) catch { _ => panic() }
  assert_eq(@arff.parse(encoded) catch { _ => panic() }, data) catch { _ => panic() }
  println(encoded)
}
```

```sh
moon run cmd/main --target js
```

输出的两行稀疏记录分别为 `{0 '2024-02-29'},{2.5}` 和 `{0 ?,1 'bad'}`。完整调用签名见 [pkg.generated.mbti](pkg.generated.mbti)。

## 格式支持

| 能力 | 0.2.17 交付行为（含 0.2.6 日期修复） |
| --- | --- |
| Numeric / Real / Integer | Weka 数值语法及 Double 表示；本库密集与稀疏读写均保留负零；Weka 3.8.6 读入稀疏负零会归一为正零，需保留符号时请使用密集输出；NaN 数值按缺失处理 |
| Nominal | 有序声明域，未观察到的类别也保留；字面量 `'?'` 与缺失不同 |
| String | 引号与转义后的文本；有具体值时稀疏输出显式写出 |
| Date | 默认格式或显式数值／英文文本日期格式；保存 UTC epoch 毫秒，见下节 |
| Relational | 嵌套属性声明、匹配的 `@end`、嵌套行与权重；空关系和缺失关系不同 |
| 属性权重 | 各类型 `@attribute` 声明末尾的 `{weight}`，包括关系属性和子列；通过 `weights=` 参数读写 |
| 实例权重 | 密集及稀疏行尾 `,{weight}`；默认 1，支持零、负数、小数及 Weka 可表示的无穷权重 |
| 稀疏默认值 | 省略 Numeric 为 0、Nominal 为首项、Date 为 epoch 0；显式 `?` 为缺失 |
| 文本／关系省略 | 以 `Cell::DictionaryZero` 表示 Weka 属性字典索引 0；全量解析在后续字典值出现时解析早先引用，增量接口即时回调该显式未解析值；收集完流式记录后，可用 `resolve_dictionary_defaults(schema, rows)` 解析并取得副本；未解析引用在稀疏写出时保留省略（含关系子记录），密集写出无法解析时明确报错 |
| 增量输入 | `StreamReader::feed` 接收文本块；`feed_utf8` 可在任意字节边界分块 |
| 增量输出 | `StreamWriter` 立即写头，每次 `write` 生成并交给 sink 一行 |

支持大小写不敏感的指令、两种引号、百分号注释和 CRLF/CR/LF。密集列、稀疏项、类别及行末权重可用逗号或水平空白分隔。引号外的 ASCII U+0000–U+0020 中，CR/LF 划分记录，其余作为分隔符。带空白的文本须加引号；行末权重的左花括号可紧接末值或稀疏行，如 `7{2.5}` 和 `{0 7}{2.5}`。稀疏索引接受 `+0` 和全角十进制数字，仍须非负、递增且不越界。与 Weka 不同，拒绝冗余逗号（如 `1,,2`、`42,`、`{a,,b}`），以免空列被意外跳过。缺失必须写 `?`。未引用的 `C:\temp\new` 保留反斜杠，只有引号内才解释转义。引号内的反斜杠可转义一个实际 LF 或单独的 CR，跨输入块仍是一条记录；反斜杠加实际 CRLF 不是单字符续行，按未闭合引号报错。跨平台建议使用字面转义 `\n`。实例权重属于交换数据，保留负权重并不表示下游机器学习算法接受它。

### Date 语义与兼容边界

和 Weka 一样，同一读取器、同一路径下的日期列会优先用上一次命名时区解释有歧义的缩写。`China Standard Time` 之后的 `CST` 仍指中国标准时间；缺失值或数值偏移不会改变该选择。其他列、其他读取器及单次 `parse_date` 不共享这一状态。写出时也按列和嵌套路径检查回读结果。例如 `yyyy-MM-dd z` 下，`1900-01-02 EAT` 与 `1900-01-02 EET` 写回后仍相差 2,572 秒。时区前可有空格或 TAB，偏移量只接受 ASCII 数字。

`AttributeType::Date(pattern)` 对应 `Cell::DateValue(epoch_ms)`。未写日期格式时采用 `yyyy-MM-dd'T'HH:mm:ss`。无时区字段按 UTC 解释，避免依赖运行机器的本地时区；有数值偏移时按偏移转换为 epoch 毫秒。写出优先使用 UTC；如果模式带时区而 UTC 写回无法还原原时间戳，则尝试能保留该时间戳的固定偏移。例如 `yyyy-MM-dd XXX` 下，`2024-01-01 +08:00` 不能直接改写为前一天的 UTC 日期。若历史偏移精确到秒、整分钟偏移又无法表示原值，`z`/`Z` 会尝试可精确回读的英文时区名。对于 `y`/`yy` 等短年模式，若短写会改变世纪，则在字段允许时写出完整年份。写出保证的是同一时间戳，不保证沿用原时区名或年份位数。

支持 Java `SimpleDateFormat` 的确定性子集：`yy/yyyy`、`G`（AD/BC）、数值或英文 `M` 月份、`d`、`D` 年内日序、`E` 英文星期、`u` ISO 星期序号、`Y/w` 美式周序日期、`W/F` 月内周及星期序号、`H/h/K/k` 小时制、`a` AM/PM、`m`、`s`、`S` 毫秒、`z` 的 UTC/GMT 固定时区、`Z`、`X/XX/XXX` 数值时区，以及单引号文字和双写单引号。英文月份、星期和 AM/PM 使用大小写不敏感的英文名称，不受运行环境 Locale 影响；解析月份／星期时接受全称或缩写，输出按格式宽度选择。Weka 对照测试将 Java Locale 固定为 `en_US`。`S` 表示毫秒数；例如 `.1` 是 1 毫秒。多数字段的重复字母数按 Java `SimpleDateFormat` 作为最小补零宽度，不限制为一到三位；月名、星期名由字段宽度选择短名或全称。相邻数字字段通过模式宽度消歧，独立数字字段读取到下一个非数字边界。格式长度为 1–256 个 UTF-16 单元；重复字段按输入顺序应用并由字段优先级确定最终日历，矛盾字段严格拒绝。

日历采用与 Java GregorianCalendar 相同的 1582 年切换规则：1582-10-04 之后为 1582-10-15；日期算法覆盖 Java Date 的有符号 64 位毫秒范围（约公元前 2.92 亿年至公元 2.92 亿年；极端值受 Double 精度约束）；`yyyy` 使用年内纪年，公元前1年对应 epoch astronomical year 0。非法日期、矛盾的年内日序／星期和切换空档严格报错，与 Weka ARFF 日期解析采用的严格日历一致，不使用宽松溢出归一化。`y`/`yy` 等年份字段恰好解析为两位数字时，按解析时的滚动 80 年窗口和完整月日时刻边界映射；Reader/StreamReader 在创建时固定该边界，独立 `parse_date` 使用调用时边界。`G` 接受／输出 AD 和 BC；日期日历可表示 Java `Date` 的有符号 64 位毫秒范围（约公元前 2.92 亿年至公元 2.92 亿年）。`Y/w/u` 采用周日为周首日、最少首周天数为 1 的美式周序日期；`W/F` 分别表示月内周和该星期在月内第几次出现，解析要求年月、星期字段且结果不得越月；1582 年 10 月切换月的 W/F 按混合历法日期序列计算；字段组合按 Weka 严格日历选择规则解析并拒绝矛盾组合；当 `Y` 比 `y` 更晚出现或未指定 `y` 时，以周年、周数（默认 1）和星期（默认周日）确定日期，`D`、`W`、`F` 必须与该日期一致；当前版本以 Double epoch 毫秒表示日期，日历覆盖 Java `Date` 有符号 long 毫秒边界；因 Double 存储和 Java 转换语义，超过 2^53 毫秒后整数毫秒精度降低，且正向 Long 边界转 Double 后按 Java 饱和转换格式化。非英文本地化名称、IANA/Windows 时区 ID 及未穷尽的字段组合仍是待补齐的 Weka 兼容工作，不意味着从项目目标中永久排除。

`parse_date` 和 `format_date` 可独立使用。稀疏省略的日期即使没有对应的日期文本也能以 epoch 0 参与验证、统计、特征编码和稀疏写出；例如 `yyyy-ww` 未指定星期，不能表示 1970-01-01（周四）。此时请用 `write_sparse` 或 `StreamWriter::new(..., sparse=true)` 保留省略项；`write` 和密集流式写出会报 `Invalid`，不会把日期改为周日或缺失。其他日期写出和数据验证会检查时间戳可否按该格式无损表示：毫秒不为整数、无时区的纯日期格式却传入非零时分秒，或没有受支持的无损表示时，都会报错，避免静默丢精度。

### Relational 与权重

```arff
@relation observations
@attribute day date 'yyyy-MM-dd'
@attribute samples relational
  @attribute value numeric
  @attribute state {ok,bad,unseen}
@end samples
@data
2024-02-29,'1,ok,{0.25}\n2,bad,{-0.5}',{2}
1970-01-01,''
?,?
```

关系值是包含 ARFF 子记录的引号字符串；换行用 `\n` 转义。`Relation([])` 表示空关系，`Missing` 表示缺失。内层可以继续声明 Relational，最多 16 层；嵌套行和单元格共同消耗全局预算。子记录和顶层记录都保留 `weight`。

## 真正的增量流式处理

`Reader::new(source)` 仍是对完整字符串的拉取读取器。对于文件、网络或其他分块输入，使用新的 `StreamReader`：

```moonbit
let reader = @arff.StreamReader::new() catch { _ => panic() }
let mut count = 0
reader.feed("@relation r\n@attribute n numeric\n@data\n1\n", fn(row) {
  // 在这里处理、转换或转发这一行；库内部没有记录队列。
  count += 1
  ignore(row)
}) catch { _ => panic() }
reader.feed("2", fn(_) { count += 1 }) catch { _ => panic() }
reader.finish(fn(_) { count += 1 }) catch { _ => panic() }
assert_eq(count, 2) catch { _ => panic() }
```

- `feed_utf8(bytes, callback)` 使用严格增量 UTF-8 解码，保留未完成字节序列，拒绝过长编码、代理码点、非法字节和截断 EOF。
- 输入只保存有界头部、当前逻辑记录和少量解码状态；头部完成后释放头部文本。`buffered_units()` 可观察文本缓冲长度，不包含有界模式和当前回调中的记录。
- 回调同步执行，返回后才继续读取。调用方控制背压；回调中若主动保存所有记录，其内存由调用方负责。
- `schema()` 在 `@data` 行完成后返回独立模式快照。`finish` 消费未换行的最后一行并检查完整性，EOF 可重复调用。
- `StreamWriter::new(schema, sink, sparse=true)` 立即发送头部；`write(row)` 验证完整的当前记录后，立即将一行字符串交给 sink；`finish()` 结束写入。文件句柄、字节编码、刷新和关闭由 sink 负责。
- 读写器遇到解析／校验／回调错误后进入失败状态；不支持重入。错误前已成功交付的记录或传输片段不会回滚，调用方应按需要使用事务或临时文件。

### 属性权重与实例权重

Weka 把属性权重写在 `@attribute` 行末，例如 `@attribute x numeric {2.5}`。它描述列，和数据行末的实例权重互不影响。使用下面的写法把两者都保留下来：

```moonbit
fn main {
  let src = "@relation r\n@attribute x numeric {2.5}\n@data\n7,{3}\n"
  let weights = @arff.AttributeWeights::new()
  let data = @arff.parse(src, weights~) catch { _ => panic() }
  assert_eq(weights.by_name["x"], 2.5) catch { _ => panic() }
  assert_eq(data.rows[0].weight, 3.0) catch { _ => panic() }
  let text = @arff.write_sparse(data, weights~) catch { _ => panic() }
  let copied = @arff.AttributeWeights::new()
  let back = @arff.parse(text, weights=copied) catch { _ => panic() }
  assert_eq(copied.by_name["x"], 2.5) catch { _ => panic() }
  assert_eq(back, data) catch { _ => panic() }
  println("attribute 2.5, instance 3")
}
```

每次读取传入新的空树。`by_name` 未列出的权重为 1；关系子列用 `weights.children["bag"].by_name["x"]`，不是按点号拆分列名。`parse` 在整份数据成功后提交权重，`read_schema`、`Reader::new` 和 `StreamReader::new` 在头部通过检查后提交。没有提供接收树时，非默认属性权重报 `Unsupported`，不会悄悄忽略。

权重树独立于 `Dataset`。`write`、`write_sparse` 和 `StreamWriter::new` 需显式传回它；不传时按全部列权重为 1 输出。列重排按名称匹配；重命名、投影或合并时请自行同步权重树，写出会拒绝不存在的路径。库的统计与特征变换不会自动应用属性权重。

## 五个完整工作流

```sh
moon run examples/ingestion --target js
moon run examples/curation --target js
moon run examples/inspection --target js
moon run examples/streaming --target js
moon run examples/relational --target js
```

| 工作流 | 输入、操作与结果 |
| --- | --- |
| [ingestion](examples/ingestion/main.mbt) | 数据接入程序读取带缺失值的数据，拟合声明域特征计划，输出带缺失掩码的矩阵和 CSV |
| [curation](examples/curation/main.mbt) | 整理工具拼接数据、显式合并类别域、重编码和重排列，再验证稀疏交换结果 |
| [inspection](examples/inspection/main.mbt) | 检查程序逐行消费稀疏数据，区分 `yyyy-ww` 的 epoch 0 与缺失并验证稀疏往返，计算样本方差及未出现类别计数 |
| [streaming](examples/streaming/main.mbt) | 模拟传输每次送入一个 UTF-8 字节，处理日期与权重并立即交给稀疏 sink，再核验结果 |
| [relational](examples/relational/main.mbt) | 多实例数据工具接入含日期的实例包，保留内层和外层权重，投影列后进行稀疏交换与关系摘要 |

示例内有断言，失败返回非零。streaming 示例用 StringBuilder 收集输出以便断言；生产 sink 可以直接写文件或网络，流式库本身不积累输出。

## 数据运算与迁移

- `Dataset { schema, rows }`、`Record { values, weight }`。从 0.1.x 迁移时，手工构造 Record 须新增 `weight: 1.0`；模式和单元格枚举增加 Date / Relational 分支。
- `read_schema` 只验证头部，不保证数据区合法。`validate_schema`、`validate_record`、`validate` 检查程序构造的数据。
- `project` 按列名选择和重排列；`slice_rows` 采用左闭右开区间；`rename` 支持同时交换列名；`recode_nominal` 保留未出现类别并拒绝冲突。
- `concatenate` 默认要求相同列契约；只有 `union_domains=true` 才合并类别域。日期格式和嵌套模式必须一致。上述运算深复制嵌套数组并保留权重。对于收集的增量记录，切片前按完整源表解析字典；拼接时先按每个来源分别解析。若一个来源仍有未解析的索引 0，而另一个在相同路径有显式值，拼接报 `Unsupported`，避免串用另一份文件的字典；此规则也适用于关系内部。
- `profile` 按记录数提供**未加权**摘要，不把权重当作重复次数；Date 使用 epoch 毫秒的数值摘要，Relational 统计缺失数、非缺失数和直接子记录数。非有限观测值及最终样本方差溢出明确报错，不返回 NaN/无穷摘要；空列和单值列的方差为 `None`，常数列为 `Some(0.0)`。统计定义、精度边界和可复现独立对照见 [统计语义与验证](docs/statistics.md)。
- `fit_features` 支持 Numeric、Date 毫秒直通和 Nominal one-hot；Text、Relational 要显式移除。`encode_features` 拒绝非有限数值和非单位权重，避免 FeatureBatch 未携带权重造成静默丢失。
- FeatureBatch 保留 `values` 和 `missing`；验证、解码和 CSV 导出都检查掩码、one-hot 唯一性和日期的毫秒精度及格式可表示性（稀疏默认值 epoch 0 除外）。单列缺失输出为 `""`，避免读取器跳过空行。`features_csv`、`feature_dictionary_csv` 分别输出数值矩阵和类别字典，不提供电子表格公式消毒。

## 资源预算与诊断

复用特征计划时按本次 `limits` 重新校验训练模式，包括关系名、列名和未出现在本批数据中的类别。编码、解码、验证与两种 CSV 导出均遵守该约束。

默认 `Limits`：16,777,216 个输入／输出 UTF-16 单元、4,096 个属性、100,000 条记录、1,000,000 个展开单元格、1,048,576 个解码词元单元。嵌套属性／记录／单元格计入共享总量；稀疏行也按展开宽度计费。另有输入 256 Mi 单元、属性 65,536、词元 16 Mi 单元的硬上限。

完整字符串 `parse`/`write` 的 `max_input` 限制整份文档；流式接口将它用于**完整头部和每条逻辑记录的上限**，累计输入可以更长，但累计记录／单元格仍受全局预算约束。流式读取按原始头部的 UTF-16 单元计量，包含 `@data` 行实际存在的行结束符（CRLF 计两个，EOF 不补换行；CR 耗尽头部预算时，等待下一字符或 `finish` 确认行尾后再提交模式和权重），读写双方都不把最终行分隔符计入数据记录，续行中的换行则计入。写出时 `max_token` 也约束格式化后的数值、权重、日期和模式；规范化后的文本比原词元长时可能返回 `Limit`，不会把失败行交给 sink。关系默认值回填会为每条记录深复制子记录，新增的各层子记录和单元格同样消耗预算，超过限制抛出 `Limit`。单个关系值需要在当前父记录内完整解码；不是对子关系值字节级懒解析。单个转义词元会使用与其长度成比例的临时内存。

`ArffError` 区分 `Syntax(line,column,message)`、`Invalid`、`Limit`、`Unsupported`。词法位置按 Unicode 标量从 1 计数，长度预算按 UTF-16 单元；语义错误不一定附位置。不自动剥离 BOM。引号内的未知转义按 Weka 行为保留反斜杠后的字符，例如 `\q` 解码为 `q`；数值解析覆盖 Weka 3.8.6 的 NaN/Infinity、Java 后缀、十六进制浮点、外围空白和指数溢出语义（NaN 数值视为缺失，NaN 实例权重按 Weka 归一为 1）。属性权重与实例权重分开保存；格式兼容差异按兼容矩阵继续推进。Weka Java 对象序列化、训练、插补和 DataFrame 查询不属于 ARFF 格式库目标；项目没有未经实测的性能承诺。

## 验证与 Weka 互操作

```sh
moon update
moon info
moon fmt --check
moon check --target wasm-gc --deny-warn
moon build --target wasm-gc --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target js --deny-warn
python -m pip install liac-arff==2.5.0
python scripts/statistics_oracle.py
python scripts/differential.py
# 日期对照使用与 CI 一致的 JDK 17.0.2+8（java 和 javac），以匹配时区数据。
# weka_interop.py 下载并校验 Weka 3.8.6；以下三个脚本也可共用 WEKA_JAR 指定的本地 JAR。
python scripts/weka_interop.py
python scripts/date_semantics.py
python scripts/date_zone_semantics.py
```

当前版本的测试覆盖核心格式、变换、嵌套预算、日期、权重、流式错误和跨块边界。LIAC-ARFF 对照保留 120 份数值／类别／文本输入、240 份密集／稀疏输出。Weka 3.8.6 对照由真实 Java 执行：254 份自建样本加 254 份 Weka 写出的输入，验证 1016 份密集／稀疏输出及 508 份流式记录回填前的稀疏转写，直接核对内部日期 epoch、权重、嵌套模式及值；日期样本包括英文月份／星期、年内日序、月内周与星期序号、12／24 小时制、AM/PM、文本字段相邻数字及历法切换。脚本同时比较 Weka 的完整／增量解析，并对 MoonARFF 逐字节输入和逐记录输出做一致性检查。

两个差分脚本都在临时副本构建，不改项目。CI 在 js、wasm-gc 执行两类独立对照，并覆盖四目标检查／构建、四个可执行目标的测试、901 组独立精确有理数统计对照和五个示例、接口及格式一致性。样本是确定性合成数据；这些结果证明所列场景的互操作，不代表全部 Weka 文件或所有日期配置均兼容。完整 Weka ARFF 格式与日期语义兼容仍是交付目标，未支持能力须按兼容矩阵逐项补齐和验证。

## 结构与来源

`scanner.mbt` / `header.mbt` / `reader.mbt` / `sparse.mbt` 处理格式；`date.mbt` 实现日期；`writer.mbt` / `sparse_writer.mbt` 负责写出；`stream.mbt` 提供分块适配；数据变换和特征运算分别实现。所有生产功能使用 MoonBit。

独立实现代码采用 [Apache-2.0](LICENSE)；内嵌的 CLDR v39 英文时区名称另遵守 [Unicode 完整许可声明](LICENSES/Unicode-CLDR-39.md)。模块许可证表达式为 `Apache-2.0 AND Unicode-DFS-2016`，各组件适用各自条款，不将 CLDR 名称误列为公有领域。分发时须保留 [第三方声明](THIRD_PARTY_NOTICES.md) 和完整 Unicode 许可文件。依据公开 ARFF 格式说明独立实现，没有移植 Weka、SciPy 或 LIAC-ARFF 的解析源码。Weka GPL JAR 仅作为外部测试程序下载和调用，不进入模块、仓库或运行时依赖；Java 桥接代码为本项目独立编写。来源和许可证边界见 [SOURCES.md](SOURCES.md)，语义查重范围见 [duplicate-check.md](docs/competition/duplicate-check.md)。代码、测试和文档使用 AI 辅助并经编译、回归及独立实现核验；不据此保证无缺陷或赛事审核通过。

许可完整性检查：`python scripts/check_licenses.py --self-test`；实际发布 ZIP 可用 `python scripts/check_licenses.py --zip /path/to/package.zip` 核对，检查不依赖联网。
