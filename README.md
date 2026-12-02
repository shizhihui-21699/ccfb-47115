# 气瓶充装前检查服务（Ruby）

液化气和工业气体充装站的充装前检查领域服务。纯 Ruby 标准库实现（Ruby 2.6+ 可跑），
不依赖任何第三方 gem；自带 minitest 测试、端到端规则演示、命令行和 JSON HTTP 服务。

规则参数全部取自现行安全技术规范和国家标准，集中在 `lib/gas_cylinder_fill/regulation.rb`，
条款出处见 [docs/REGULATION.md](docs/REGULATION.md)。

## 题目要求与实现对照

| 题目难点 | 实现位置 | 行为 |
|---|---|---|
| 每只钢瓶有钢印编号、制造年份、上次检验日期 | `Cylinder` (`lib/gas_cylinder_fill/cylinder.rb`) | 钢印编号正则校验、重复编号拒绝建档；制造日期/年份、检验日期、容积、皮重、瓶阀接口、历史介质全部入台账 |
| 不同介质检验周期不同，超期必须拒充 | `FillingService#check_inspection` + `Regulation::INSPECTION_CYCLE_YEARS` | LPG民用4年、氧/氢/空气等一般气体3年、氮/惰性气体5年、腐蚀性气体2年、溶解乙炔3年、高纯其他8年；按 `上次检验日期+周期` 算下次检验日，超期返回 `INSPECTION_OVERDUE` 拒充；无检验日期从制造日期起算首次检验 |
| 到报废年限必须拒充 | `Cylinder#retirement_date` + `check_retirement` | 表3-5年限：燃气气瓶(民用LPG)8年、钢质无缝(氧气瓶)20年、溶解乙炔20年、腐蚀性钢瓶12年等；支持安全评估延长并受规程上限约束（燃气瓶最长12年、钢质无缝/铝合金最长30年）；到年限当天即拒充 `CYLINDER_SCRAPPED` |
| LPG按瓶容积和介质密度算最大充装量，高温往下修正，充装系数照规程取 | `FillCalculator` + `TemperatureCorrection` | 规程系数法 `V×0.42`（TSG 23-2021 表B-2 液化石油气0.42kg/L）；密度校核 `F≤0.97×ρ(60℃)`（8.6.5.2）取严；环境温度>30℃按液相膨胀系数折减 `k=1/(1+β(T-30))`，β=0.0024/℃ |
| 氧气瓶和可燃气瓶瓶阀接口不同，绝不能混充 | `InterfaceGuard` + `Regulation::VALVE_INTERFACES` | 按 GB 15383-2011/GB 7512-2023 建接口矩阵：氧气/空气/氮/CO2 为 G5/8 或 W21.8-14 **右旋**；可燃无毒气体 G5/8 **左旋**、氢/天然气 W21.8-14 **左旋**、气相LPG M22×1.5**左旋**、乙炔专用**夹箍**；同时校验气瓶阀允许型式、实际充装接头一致性、气体燃烧族硬隔离，三重拦截 |
| 上次充的是别的介质要先置换 | `PurgeRecord` + `check_purge_requirement` + `record_purge!` | 上次介质与本次不同，或可燃气瓶检验后首次充装，检查结论为 `needs_purge`（`PURGE_REQUIRED`）；置换/抽真空记录（方式、残留分析限值判定）合格后复检才放行；置换前 `fill!` 直接抛 `FillBlockedError`，没有绕过入口 |
| 充装后称重超装要倒出 | `FillRecord` + `weigh_fill!`/`drain_excess!`/`release_fill!` | 充装即复检称重（毛重减皮重或直接净重），超温度修正上限标记 `overfilled` 并记录超装量；`release!` 对未处置记录抛 `ReleaseBlockedError`（对应8.6.5.1“超量气瓶未处置不允许出站”）；倒出后复检 `corrected` 才能放行，支持分批倒出、复检称重、幂等重试 |
| 充装系数照气瓶安全技术规程取 | `Regulation::FILLING_COEFFICIENTS` / `MEDIA_SPECS` | 收录 LPG 0.42、丙烷0.41、正丁烷0.51、异丁烷0.49、丙烯0.42、液氨0.53、液氯1.25、CO2(15MPa)0.60 等附件B数值 |
| （规程补充的充装前检查项） | `check_physical_items` | 外观损伤、附件损坏、无剩余压力、氧气瓶沾油脂（8.6.3.2）；压缩气体20℃压力换算不超公称工作压力（8.6.4） |

## 快速开始

环境：Ruby 2.6+（开发验证用系统 `/usr/bin/ruby` 2.6.10，minitest 5.11 为系统自带）。
无需 `bundle install`，无需任何第三方 gem。

```bash
# 1) 端到端规则演示：13只种子钢瓶 + 8个接头，30个内置断言场景全部跑一遍
ruby examples/demo.rb
# 或
ruby bin/fill_station demo

# 2) 全部单元/集成测试（75个用例，340+断言）
ruby test/run_all.rb
# 或
rake test

# 3) 命令行做一次检查（JSON 请求，结果打印中文报告；退出码 0放行/3需置换/1拒充）
echo '{"cylinder_code":"YSP355-22-0101","medium_key":"lpg","ambient_temp_c":38,"connector_id":"CN-LPG-M22L"}' \
  | ruby bin/fill_station check
ruby bin/fill_station media            # 输出介质/周期/系数/接口目录
```

## HTTP 服务

```bash
ruby bin/fill_station serve --port 9292                 # 用内置种子站
ruby bin/fill_station serve --port 9292 --data data/station_seed.json  # 用JSON台账
```

`data/station_seed.json` 由 `ruby script/export_seed.rb` 按固定基准日导出，
包含13只覆盖各种场景的钢瓶（合格/超期/报废/评估延长/换介质/检验后首充/超装演示等）和8个充装接头。

主要接口（请求/响应均为 JSON）：

```
GET  /health                         服务信息
GET  /api/media                      介质规程目录（周期/年限/系数/允许接口）
GET  /api/cylinders                   台账钢瓶列表
GET  /api/cylinders/:code            单只钢瓶
POST /api/inspections                充装前检查 -> {report: {decision, findings, max_fill_kg, fill_limit}}
POST /api/purges                     登记置换/抽真空记录（残留超标返回422）
POST /api/fills                      检查+充装+充装后复检称重/压力（前置不通过422并带report）
POST /api/fills/:id/weigh            复检衡器读数
POST /api/fills/:id/drain            超装倒出（body可空，默认倒到上限）
POST /api/fills/:id/release          出站放行闸门（未处置超装/超压返回422）
GET  /api/fills/:id                   充装记录与处置事件
```

curl 示例（高温 LPG 检查）：

```bash
curl -s -X POST http://127.0.0.1:9292/api/inspections \
  -H 'Content-Type: application/json' \
  -d '{"cylinder_code":"YSP355-22-0101","medium_key":"lpg","ambient_temp_c":40,"connector_id":"CN-LPG-M22L"}'
# decision=allow, max_fill_kg=14.561（35.5L×0.42=14.91，40℃修正因子0.97656）
```

完整超装处置链路见 `test/api_app_test.rb` 的 `test_full_overfill_drain_release_flow`，
以及 `examples/demo.rb` 的 S1–S12 场景输出。

## 代码结构

```
lib/gas_cylinder_fill/
  regulation.rb      规程常量：检验周期表9-1、设计年限表3-5、附件B充装系数、GB15383接口矩阵、介质目录
  errors.rb          领域异常基类与 FillBlockedError
  medium.rb          Medium 介质参数对象 + MediaCatalog
  interface.rb       Connector 接头 + InterfaceGuard 接口/燃烧族防错装
  cylinder.rb        Cylinder 钢瓶（钢印、日期、周期/报废计算、状态）
  finding.rb         Finding / FillRequest / InspectionReport
  temperature.rb     高温修正因子与密度膨胀
  fill_calculator.rb 液化气体最大充装量（系数法+密度校核+温度修正）、压缩气体压力换算
  purge.rb           PurgeRecord 置换记录与残留判定
  records.rb         FillRecord 状态机 + Ledger 台账
  repository.rb      CylinderRepository（含JSON加载）+ Station 站场聚合
  seed.rb            演示种子站（日期相对运行日生成）
  service.rb        FillingService 核心编排：检查门/置换/充装/复检/倒出/放行
  api_app.rb         传输无关 JSON API（路由+状态码），测试直接调用
  server.rb         WEBrick 薄适配层（CLI serve 使用）
  text_report.rb     中文终端报告
  demo.rb            30个内置断言的端到端演示
  cli.rb             命令行
test/                minitest 用例（规程常量/日期门/接口安全/置换/计算/超装流程/API/JSON台账）
examples/demo.rb     演示入口
bin/fill_station     CLI 可执行入口
script/export_seed.rb 导出 data/station_seed.json
docs/REGULATION.md   规则条款与出处对照
```

## 关键计算口径

LPG 最大允许充装量（`FillCalculator.liquefied`）：

```
m_系数 = V(L) × F(kg/L)                 # F=0.42，TSG 23-2021 附件B-2
ρ(60℃) = ρ20 / (1 + β×(60-20))          # β=0.0024/℃（商用LPG液相体膨胀系数）
F_密度 = 0.97 × ρ(60℃)                  # 8.6.5.2(1)：不大于最高使用温度下液体密度的97%
m_法定 = min(m_系数, V × F_密度)          # 两者都不得突破，取严
k_高温 = 1 / (1 + β×max(0, T_amb - 30))  # 站控加严：>30℃按热膨胀下修
m_允许 = round3(m_法定 × k_高温)
```

以 YSP35.5（35.5L、皮重16.5kg）为例：常温上限 14.91kg（标称15kg瓶，与 GB 5842-2023
型号 YSP35.5/14.8 的允许充装量同一量级）；38℃ → 14.629kg；40℃ → 14.561kg；50℃ → 14.227kg。
温度修正阈值和 β 都是站规程可配置参数（`Regulation::TEMP_CORRECTION_START_C`、
`Medium#expansion_beta`、`FillingService` 的 `weighing_tolerance_kg`）。

压缩气体（氧/氢/氮等）不按质量系数，按 `P20 = (P_T + Patm) × 293.15/(T+273.15) - Patm`
把实测压力换算到20℃，不得超过气瓶公称工作压力（8.6.4）。

## 生产化说明

当前台账和记录是内存实现，接口已按可替换边界设计：`CylinderRepository` 可换成数据库/
气瓶充装信息平台适配器（TSG 23-2021 要求充装前后检查记录、充装信息上传追溯平台并保存）；
`Ledger` 可换成持久化；`ApiApp` 可挂到任意 Rack/框架。WEBrick 适用于站端单机/演示，
多终端并发时建议换 Puma 等多线程服务器并给台账写入加锁，或把 `FillingService` 放到
事务化后端。实际部署还需对接电子识读标志扫码、衡器串口读数、充装许可与使用登记数据。

## 法规与标准依据

详见 [docs/REGULATION.md](docs/REGULATION.md)，主要依据：

- TSG 23-2021《气瓶安全技术规程》（含2024年第1号修改单）：表3-5设计使用年限、
  表9-1定期检验周期、8.6.3充装检查与禁止情形、8.6.5充装系数与复检超装处置、附件B充装系数
- GB 15383-2011《气瓶阀出气口连接型式和尺寸》：FTSC气体分组与各气体接口螺纹/旋向/夹箍
- GB 5842-2023《液化石油气钢瓶》、GB 7512-2023《液化石油气瓶阀》（2023-12-01实施）：
  YSP型号与允许充装量、M22×1.5/M27×1.5左旋出气口、-40~60℃使用环境
