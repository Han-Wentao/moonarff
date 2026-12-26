# 统计语义与数值回归

## 定义与范围

`profile(dataset)` 首先校验数据，再按非缺失记录统计。Numeric 返回 `NumericProfile`，Date 返回 epoch 毫秒的 `DateProfile`。

- `count` 只数非缺失值，`missing` 只数 `Missing`；未加权，不把 `Record.weight` 当作频数、概率或可靠性权重。
- 均值为 `sum(x) / n`；样本方差为 `sum((x - mean)^2) / (n - 1)`，不是总体方差。
- 空列的极值、均值、方差均为 `None`；只有一个非缺失值时方差为 `None`。两个及以上相同有限值的方差精确为 `Some(0.0)`。
- ARFF 允许的无穷数值可由格式层读写，但不能构成有限统计摘要。`profile` 对任何非有限观测值明确返回 `Invalid`；NaN 在数据校验阶段已经被拒绝。
- 有限观测值的最终方差超出 Double 范围时返回 `Invalid`。可表示的次正规方差不因平方和提前溢出而丢失；真正小于 Double 最小可表示量的结果仍会按浮点规则下溢为零。
- Date 方差的单位是毫秒平方；Relational 摘要只数直接子记录，不递归混合不同模式的数值。

## 0.2.12 极值判定

通常仍用下述三遍补偿算法。接近 Double 最大值时，普通浮点求值可能把有限方差舍入到无穷，也可能把应溢出的方差算成最大有限值。此时额外扫描一次，利用 MoonBit 标准库 BigInt，把有限观测写成 `x = k × 2^-1074`，精确累加 `S = sum(k)` 和 `Q = sum(k²)`。在最高指数段按 `2^971` 的间距对 `(nQ-S²)/(n(n-1) × 2^3119)` 做最近偶数舍入，只有舍入越过最大指数才报错。远超上界时由极差给出的下界直接拒绝。68 组新增临界样本以 Python Fraction 换算的 binary64 结果为准，有限方差逐值严格相等。

## 0.2.9 修复根因

旧算法以 `old * ((n - 1) / n) + x / n` 更新在线均值，再累加 `(x - old) * (x - mean)`。大偏移时，舍入后的均值会使两个偏差乘积失真。例如两个**可精确表示**的值 `10000000000000000`、`10000000000000002`，精确均值位于两者之间、不能由 Double 精确表示，但样本方差可精确表示为 **2**。旧代码返回 **4**。重复的 `0.1` 还会引入均值漂移及伪方差。

新实现保持公开接口和未加权语义，进行三次线性扫描，额外空间为 O(1)：

1. 计数和求极值，直接处理空列、单值与常数列。
2. 选择防溢出的极值中点 `c`，用 `s = max(abs(min-c), abs(max-c))` 缩放；对 `z=(x-c)/s` 使用 Neumaier 补偿求和得到归一化均值 `a`。
3. 再扫描 `d=z-a`，补偿累加 `Q=sum(d*d)` 和 `R=sum(d)`；校正中心舍入得到 `M2 = Q - R*(R/n)`，最后以 `s * (s * (M2/(n-1)))` 恢复单位。

上述校正式来自恒等式 `sum((z-mean(z))^2) = sum((z-a)^2) - sum(z-a)^2/n`，不依赖 `a` 恰好为可表示的精确均值。缩放也避免 `[-1e154, 0, 1e154]` 的中间平方和溢出：其最终样本方差仍为约 `1e308`，应成功，而不是提前报错。

上述归一化均值只用于方差。返回的均值在同一次扫描中另行计算：将每个有限 Double 表示为 `2^-1074` 的整数倍，按 32 位分段精确累加，再将总和除以非缺失值个数，按最近值舍入到 Double，正中间取偶数。这样即使正负大数几乎完全抵消，也能保留余量。例如 `[45e15, -14e15, -31e15, 1]` 返回 `0.25`。输入转成 Double 时已丢失的精度无法恢复，样本方差也不保证不同排列逐位相同。

## 可复现的独立验证

```sh
moon test --target js --deny-warn
python scripts/statistics_oracle.py
# PowerShell: $env:ORACLE_TARGET='wasm-gc'; python scripts/statistics_oracle.py
ORACLE_TARGET=wasm-gc python scripts/statistics_oracle.py
ORACLE_TARGET=wasm python scripts/statistics_oracle.py
ORACLE_TARGET=native python scripts/statistics_oracle.py
```

Oracle 只依赖 Python 标准库，使用 `Fraction.from_float` 将实际二进制输入精确转成有理数，直接计算定义中的均值与样本方差，再与 Python `statistics.variance` 的有理数结果交叉检查。预期值不调用本项目统计代码，也不复制其算法。脚本仅在临时副本生成测试，不将生成数据混入生产代码。

877 组确定性合成用例覆盖：空值、单值、常数、混合缺失、正负大偏移及微小离散、倒序／变号、多个指数范围、次正规数、最终真溢出与中间伪溢出、日期毫秒、非单位及负实例权重。方差对照的界限为相对 `2e-13` 或 4 个最小次正规量取大者，精确零严格比较；均值与精确有理数舍入到 Double 的结果直接比较，另用位模式检查下溢零的符号。该测试界限是本矩阵的判定值，不是所有 Double 输入的全局误差定理。

固定用例还从真实 `parse → profile` 入口及 `write/write_sparse → parse → profile` 链路验证日期与权重。CI 在 js、wasm、wasm-gc、Linux native 四个后端各自执行全部测试、五个示例及独立统计 oracle。

这些证据不等于组织方正式验收通过，也不证明不存在其它缺陷。
