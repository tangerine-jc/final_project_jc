# Are morning flights really more punctual?

The working analysis covers February and August 2025, with 1,107,262 BTS domestic flight records. The source inventory and the airport ranking cover all 12 months (7,001,619 records, 352 origins). Both pilot months pass the same cleaning and aggregation code. The published-in-repo pilot tables let teammates edit their sections immediately.

## 图表报告（2026 年 12 月 1 日）

现有试跑成果已整合为一份完整 R Markdown 报告，包含 7 张图、结果表、解释、详细进度和下一步分工。图表覆盖样本分母、24 小时晚到率、月份对比、同航线差值、机场季节、纽约三机场和旅程中断。全部结果使用 2025 年 2 月与 8 月。

[打开可编辑的完整 Rmd](flight_progress_report.Rmd) · [下载已渲染的 HTML 报告](https://github.com/tangerine-jc/final_project_jc/raw/refs/heads/main/reports/flight_progress_report.html)

在仓库根目录用 RStudio 打开 Rmd 并 Knit，即可查看带图的报告。HTML 下载后可直接在浏览器打开，图像均嵌在文件内。也可在已配置 Pandoc 的 R 会话中运行以下命令。

```r
rmarkdown::render("flight_progress_report.Rmd", output_dir = "reports")
```

## 项目进度（2026 年 11 月 30 日）

全年数据清单与机场排名已经完成。四个分析模块目前使用 **2025 年 2 月和 8 月**的数据。下表中所有晚点率、中断率和百分点差均来自这两个月。

| 工作项与负责人 | 当前状态 | 已有成果 | 下一项验收 |
|---|---|---|---|
| 数据清单与机场名单 · Junze | 全年已核对 | 12 份月文件共 7,001,619 条原始记录，覆盖 352 个出发机场。已记录每份文件的行数和校验和。[数据清单](outputs/pilot/data_manifest.csv) | 全年清洗后，将每月的保留数与这里的原始行数对账。 |
| 清洗与质量检查 · Junze | 两个月已验收 | 2 月 504,884 条、8 月 602,378 条，五张汇总表已生成。两月的候选重复键、无效计划时刻和晚点标记冲突均为 0。已核对 26 个边界与状态例子、24 条真实记录，以及 JFK 和 AA 执飞的 JFK→LAX 航班计数。[复核脚本](scripts/check_pilot.R) | 运行全部 12 个月，逐月核对未知结局、重复候选和各张表的分母。 |
| 总体晚点 · Chengshun | 试跑图表已完成 | 24 小时曲线已生成。早班有 39,543 / 293,818 个有效完成航班晚到（13.46%），较晚班为 186,904 / 735,071（25.43%），相差 −11.97 个百分点。[总体分析](site/_sections/overall.Rmd) | 给出全年及逐月差值，把早班截止时间分别改到 08:59、10:59 再比较。 |
| 可比航线 · Zhiyue | 试跑分层已完成 | 同一有向航线、航司和月份内，两组各至少有 30 条有效完成记录。筛选后保留早班的 49.6%、较晚班的 41.0%。可比样本粗差为 −13.47 个百分点，同层加权差为 −13.62 个百分点。[航线分析](site/_sections/routes.Rmd) | 用全年数据重算差值与覆盖率，再核查每组最低样本量改为 20 或 50 后的结果。 |
| 机场与季节 · Cecilia | 全年名单已定，热图已试跑 | 全年出发量前 20 与 JFK、LGA、EWR 合并去重后共 21 个机场。热图已显示 2 月和 8 月的差异，春秋两季尚无试跑数据。[机场排名](outputs/pilot/airport_ranking.csv) | 补齐四季，核对每个机场早晚两组的分母，写出纽约三机场案例。 |
| 旅程中断 · Cindy | 试跑图表已完成 | 按合格计划航班统计，早班与较晚班的取消率分别为 1.10% 和 1.28%，备降率为 0.22% 和 0.32%，严重中断率为 5.43% 和 10.93%。三项指标在两组中的未知数均为 0。[中断分析](site/_sections/disruptions.Rmd) | 全年重算三项指标，并说明纳入取消和备降后，早晚班比较的结论有何变化。 |
| 报告、网站与复现 · Zhiyue / Cindy / Junze | 本地试跑版已验收 | 首页、方法、四个专题和完整报告共 7 页。已检查桌面与手机宽度，也已从全新仓库副本重建全部试跑汇总表，结果一致。[报告源文件](site/report.Rmd) | 写入全年结果、相关文献和局限，复现全年版本，再核对网页与报告数字。 |
| 视频与提交 · Cecilia / Cindy / 全组 | 待最终图表定稿 | 仓库已有供录屏的小时曲线、航线比较、中断图和机场热图。旁白视频、正式网站发布与课程提交待完成。 | 录制不超过 2 分钟的旁白视频，嵌入首页，检查公开链接并完成提交。 |

## 在 RStudio 接手

从仓库根目录开始。在 RStudio 打开本项目或把工作目录设为本仓库。需要 R、Pandoc（RStudio 自带）以及这些 R 包。仅在缺少包时安装。

```r
install.packages(c("dplyr","readr","tidyr","ggplot2","knitr","rmarkdown","digest"))
```

直接预览页面时，在 RStudio 的 Terminal 运行下面第一行。随后打开本地生成的 `preview/pilot/index.html`。修改自己负责的 Rmd 后，再运行同一行。渲染器会同时更新专题页和完整报告。

```sh
Rscript --vanilla scripts/render.R pilot
```

从原始 ZIP 复现时，按以下顺序运行。保留 `data/bts/2025` 内全部 12 个 ZIP，因为试跑版的机场名单也按全年筛选。

```sh
Rscript --vanilla scripts/build_data.R pilot
Rscript --vanilla scripts/check_pilot.R
Rscript --vanilla scripts/render.R pilot
```

全年分析入口是 `Rscript --vanilla scripts/build_data.R annual`，随后运行 `Rscript --vanilla scripts/render.R annual`。全年表写入 `outputs/annual`，页面写入 `preview/annual`。本次交接已验证 pilot；全年结果留给下一阶段运行和验收。每次构建会替换相应范围的生成表，修改清理规则请编辑 R 源码。

## 五人分工和修改入口

| 负责人 | 现在打开 | 建议首先完善的工作 |
|---|---|---|
| Junze Cao | [清洗函数](R/flights.R) · [数据构建](scripts/build_data.R) · [试跑检查](scripts/check_pilot.R) | 维护指标字典和五张表，切到全年后逐月复核缺失、重复、有效分母和机场覆盖 |
| Chengshun Zhao | [总体分析](site/_sections/overall.Rmd) | 小时曲线、早晚分母已就绪。加每月差值，再比较早班截至 08:59 / 10:59 两种定义 |
| Zhiyue Liu | [同航线比较](site/_sections/routes.Rmd) · [完整报告](site/report.Rmd) | 核对各组覆盖率与权重。比较门槛改为 20/50 后的结果，完善相关工作与讨论 |
| Cecilia Zhao | [机场季节分析](site/_sections/airports.Rmd) · [机场选择表](outputs/pilot/airport_ranking.csv) | 用 JFK/LGA/EWR 写一个具体案例，并核对热图里两组各自的分母。根据封版图剪辑旁白视频 |
| Cindy Wang | [中断分析](site/_sections/disruptions.Rmd) · [首页](site/index.Rmd) · [导航](site/_nav.html) | 核查取消、备降和严重中断是否支持相同判断。整合页面，成片后嵌入不超过两分钟的视频 |

Methods 共用 [数据与方法](site/_sections/methods.Rmd)。报告直接嵌入四个分析模块。每人改自己的文件、在本地渲染并复核数字，再提交到团队仓库。

## 统一指标与数据表

航班按始发地**当地计划出发时间**分组。06:00–09:59 为 morning，10:00–21:59 为 later，其余有效小时为 overnight。2400 归午夜。主指标为未取消、未备降且有到达延误记录的航班中，ArrDelay 至少 15 分钟的比例。负延误表示提前。所有百分点差统一使用早班减较晚班。 [BTS 字段字典](https://www.transtats.bts.gov/Fields.asp?gnoyr_VQ=FGJ)

| outputs/pilot 内文件 | 一行代表什么 |
|---|---|
| monthly_qa.csv.gz | 一个试跑月，列出原始数、基础字段无效、时刻无效、合格数、重复候选和晚点标记冲突 |
| hourly_counts.csv.gz | 年月 × 计划出发小时 |
| route_carrier_month_counts.csv.gz | 有向起降机场 ID × 报告航司 × 年月 × 计划出发小时 |
| airport_month_counts.csv.gz | 始发机场 × 年月 × 计划出发小时 |
| daily_period_counts.csv.gz | 报告日期 × 出发时段 |
| data_manifest.csv | 一个源 ZIP 的文件名、大小、SHA-256、来源、原始数、机场数 |
| airport_ranking.csv | 一个机场在 2025 年的原始有效日期和机场字段记录数、排名及纳入标记 |

`n_eligible` 是日期、起降机场和计划出发时刻有效的航班数。`n_arrival_valid` 是主指标分母，`n_late15` 是分子。取消和备降各有独立计数，分母为 `n_eligible`。`n_severe` 对取消、备降或有效完成且到达晚点至少 60 分钟的并集只计一次。每个中断指标另有对应未知计数。跨月合并先相加分子与分母。疑似重复用日期、航司、航班号、起降机场 ID 和计划出发时刻标记，出现时回查源表后决定处理方式。试跑月候选为零。

## 验收与范围记录

- QA 包括 26 个固定边界和状态例子，以及 [24 条可按行号定位的真实航班](qa/pilot_examples.csv)。检查脚本逐月独立复算 JFK 和 AA 的 JFK→LAX 早晚班分母、晚到数，并与所有汇总表对账。源行号从 CSV 首条数据记录记为 1。
- 分层单位为有向航线 × 航司 × 年月。每组须有至少 30 条有效完成记录。报告同时显示全量粗差、可比样本粗差、同层加权差及两组保留比例。
- 全年报告出发量前 20 的机场与纽约三机场取并集，共 21 个。LGA 和 EWR 位列前 20；JFK 位列第 22。试跑热图中冬季只有 2 月，夏季只有 8 月，空季节显示灰色。
- 与助教沟通时，当前可交付的是美国机场和季节分析。美国长期气候专题还需匹配机场坐标与气候图层，跨大陆比较还需一致的海外航班时间和结局定义。范围决定以当前 2025 美国 BTS proposal 为准。
- 团队后续补充全年解释、文献、敏感性分析、视频与线上发布。图表数据在 R Markdown 构建时计算。 [项目 proposal](proposal.md)

## 进度勾选总结

- [x] 已核对全年 12 份数据文件，确定 352 个出发机场及 21 个重点展示机场。
- [x] 已完成 2 月和 8 月的清洗、五张汇总表和逐项质量核对。
- [x] 四个分析模块均已有真实试跑结果、图表、负责人和可编辑的 Rmd。
- [x] 七页本地预览已通过检查，试跑数据已在全新仓库副本中复现。
- [ ] 完成全部 12 个月的清洗对账，生成并验收全年分析结果。
- [ ] 完成早班时间与分层门槛的敏感性分析、四季比较和纽约三机场案例。
- [ ] 定稿报告并复现全年网站，录制和嵌入视频，验证公开链接。
- [ ] 提交团队成果，各成员提交个人互评。
