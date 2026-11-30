# Are morning flights really more punctual?

The working analysis covers February and August 2025, with 1,107,262 BTS domestic flight records. The source inventory and the airport ranking cover all 12 months (7,001,619 records, 352 origins). Both pilot months pass the same cleaning and aggregation code. The published-in-repo pilot tables let teammates edit their sections immediately.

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
