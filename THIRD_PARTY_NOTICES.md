# Third-party notices / 第三方版权与许可声明

The independently written MoonARFF implementation is licensed under Apache-2.0
(see `LICENSE`). This does not relicense the bundled Unicode data. The module
license expression is `Apache-2.0 AND Unicode-DFS-2016`: comply with the applicable
terms for each component, rather than choosing one license for all components.

## Unicode CLDR v39: English time-zone names

- Copyright © 1991-2021 Unicode, Inc. All rights reserved.
- License: Unicode License Agreement - Data Files and Software (2016), SPDX
  `Unicode-DFS-2016`. The complete historical upstream notice, including its
  associated Terms of Use, is preserved verbatim in
  [LICENSES/Unicode-CLDR-39.md](LICENSES/Unicode-CLDR-39.md).
- Upstream: OpenJDK `jdk17u`, tag `jdk-17.0.2-ga`,
  [src/java.base/share/legal/cldr.md](https://github.com/openjdk/jdk17u/blob/jdk-17.0.2-ga/src/java.base/share/legal/cldr.md),
  Git blob `2f21c45c2fe6638ec16e36cb7766467ed35c22b9`;
  notice SHA-256 `f2bd33ded550a05d59e8f659416ef382490504548d846e6388b1dffd273aa077`.
- Covered bundled derivatives: English time-zone display names and abbreviations
  queried from Java 17.0.2 `DateFormatSymbols` / `Locale.US` and encoded in
  `date_zone.mbt:date_named_zones` and
  `date_zone_rules.mbt:date_zone_rule_names`. These mappings are selected,
  reorganized and associated with zone identifiers and parsing metadata;
  generated name-equivalence masks also derive from these names.
- These name data are **not covered by the IANA tzdb public-domain statement**.
  Preserve this notice and the full Unicode notice with redistributed copies
  or associated documentation, including when copying generated tables into
  another project. Do not replace the historical notice with only a link or a
  newer Unicode license. No endorsement by Unicode is implied.
- Earlier releases containing these unchanged tables omitted this notice. Use
  0.2.10 or retain these associated notices when redistributing older copies;
  this correction does not rewrite historical Git trees or published archives.

## IANA tzdb 2021e: numerical zone rules

Numerical transition instants, offsets and daylight-saving facts queried through
Java 17.0.2 `ZoneInfo` are based on IANA tzdb 2021e. That time-zone database's data
are public domain; this statement does not apply to CLDR display-name data.
`date_zone_rules.mbt` combines these rule facts with the separately licensed name
mapping described above. The developer generator contains independently written
adapter code; it does not copy Java implementation source.

## External references and test programs

Weka 3.8.6 (GPLv3) and LIAC-ARFF 2.5.0 (MIT) are separately downloaded test
programs, not bundled production dependencies. Their source/binaries are not
redistributed in the module. Independent adapters and synthetic fixtures are
MoonARFF code under Apache-2.0. See `SOURCES.md` for exact sources, hashes and the
MoonBit standard-library dependency boundary. No GPL exception is claimed for
copied JDK or Weka implementation code; no such code is included here.

本项目独立实现代码继续采用 Apache-2.0；随包的 CLDR 名称数据另受上述 Unicode
许可约束。IANA 时区数值事实的公有领域属性不能替代 CLDR 的版权与许可声明。
