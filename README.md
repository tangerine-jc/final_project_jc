# Are morning flights really more punctual?

The annual analysis covers January–December 2025, with 7,001,619 reported domestic flight records and 352 origin airports.

## 全年报告与项目进度（2026 年 12 月 1 日）

打开 [完整 R Markdown 报告](flight_progress_report.Rmd)，或[下载可直接阅读的 HTML](https://github.com/tangerine-jc/final_project_jc/raw/refs/heads/main/reports/flight_progress_report.html)。报告中的七张图覆盖全年。热图下方可展开 84 格的支撑数据，中断图下方可展开逐月计数与未知状态。

| 工作项 | 全年交付与验收 |
|---|---|
| 数据工程 · Junze | 12 个源文件、7,001,619 条记录，月度质量日志和四张不同粒度的分析表已逐月对账。[全年数据](outputs/annual) · [验收脚本](scripts/check_annual.R) |
| 总体分析 · Chengshun | 早班晚到率 13.15%，较晚班 26.37%。早班分别截至 08:59、09:59、10:59 时，差值为 −13.12、−13.22、−13.38 个百分点。 |
| 同航线分析 · Zhiyue | 主门槛 30 条下共 22,649 层，两组覆盖 56.07% 与 46.70%。20、30、50 条门槛的同层加权差为 −14.35、−14.50、−14.60 个百分点。 |
| 机场专题 · Cecilia | 21 个预选机场的 84 个四季单元均达到双边门槛。纽约三机场夏季差值均最负，完整报告列出每个单元的两组晚到数与分母。 |
| 中断分析 · Cindy | 按全部合格计划航班计算，早班严重中断率 5.43%，较晚班 11.64%。较晚班有 1 条严重中断状态未知，月表单独列出。 |

## 在 RStudio 复现

从仓库根目录打开项目。依赖为 R、Pandoc（RStudio 自带）以及 dplyr、readr、tidyr、ggplot2、knitr、rmarkdown 和 digest。全年小表已提交，可直接在 RStudio 打开根目录的报告并 Knit。要从原始 ZIP 重建并复核，再依次运行：

```sh
Rscript --vanilla scripts/build_data.R annual
Rscript --vanilla scripts/check_annual.R
Rscript --vanilla -e 'rmarkdown::render("flight_progress_report.Rmd", output_dir="reports")'
```

网站预览使用 `Rscript --vanilla scripts/render.R annual`，从 `preview/annual/index.html` 打开。历史 2 月与 8 月的试跑表保存在 `outputs/pilot`，可用 `scripts/check_pilot.R` 复核。

## 统一指标与数据表

航班按始发地**当地计划出发时间**分组。06:00–09:59 为 morning，10:00–21:59 为 later，其余有效小时为 overnight。2400 归午夜。主指标为未取消、未备降且有到达延误记录的航班中，ArrDelay 至少 15 分钟的比例。负延误表示提前。所有百分点差统一使用早班减较晚班。 [BTS 字段字典](https://www.transtats.bts.gov/Fields.asp?gnoyr_VQ=FGJ)

| outputs/annual 内文件 | 一行代表什么 |
|---|---|
| monthly_qa.csv.gz | 一个月，列出原始数、基础字段无效、时刻无效、合格数、重复候选和晚点标记冲突 |
| hourly_counts.csv.gz | 年月 × 计划出发小时 |
| route_carrier_month_counts.csv.gz | 有向起降机场 ID × 报告航司 × 年月 × 计划出发小时 |
| airport_month_counts.csv.gz | 始发机场 × 年月 × 计划出发小时 |
| daily_period_counts.csv.gz | 报告日期 × 出发时段 |
| data_manifest.csv | 一个源 ZIP 的文件名、大小、SHA-256、来源、原始数、机场数 |
| airport_ranking.csv | 一个机场在 2025 年的原始有效日期和机场字段记录数、排名及纳入标记 |

`n_eligible` 是日期、起降机场和计划出发时刻有效的航班数。`n_arrival_valid` 是主指标分母，`n_late15` 是分子。取消和备降各有独立计数，分母为 `n_eligible`。`n_severe` 对取消、备降或有效完成且到达晚点至少 60 分钟的并集只计一次。每个中断指标另有对应未知计数。跨月合并先相加分子与分母。疑似重复用日期、航司、航班号、起降机场 ID 和计划出发时刻标记，出现时回查源表后决定处理方式。全年候选为零。

## 下一步方向

优先对总体差值计算按日期区块重抽样的区间，并在纽约三机场内按季节进行共同航线比较，记录两组覆盖率。团队随后整合文献、核对英文网站与报告数字，完成不超过 120 秒的旁白视频和课程提交。

- [x] 全年数据与五张表逐月验收。
- [x] 总体、同航线两项敏感性分析完成。
- [x] 机场四季、纽约案例和中断事件分析完成。
- [x] 中文全年 Rmd 与带图 HTML 已生成。
- [ ] 进一步量化不确定性，完成网站、视频与课程提交。

## Weather and flight punctuality

The [weather page](site/weather.Rmd) extends the 2025 flight analysis to the same 21 airports as the seasonal study. It joins the original BTS flight records to the Iowa Environmental Mesonet ASOS archive by origin and scheduled departure time. The page documents the weather categories, time-zone and matching rules, denominators, date bootstrap and adjusted interaction model.

From the repository root, use R 4.2 or later, Pandoc, and the packages below.

```r
install.packages(c("clock", "curl", "data.table", "digest", "dplyr", "fixest",
                   "ggplot2", "jsonlite", "knitr", "plotly", "readr",
                   "rmarkdown", "scales", "tidyr"))
```

```sh
Rscript --vanilla scripts/build_weather.R
Rscript --vanilla scripts/analyze_weather.R
Rscript --vanilla scripts/check_weather.R
WEATHER_FIGURE_DIR="$PWD/preview/annual/weather-figures" Rscript --vanilla scripts/render.R annual
```

Open `preview/annual/weather.html` for the rendered page and `preview/annual/weather-figures/` for the four 300 dpi PNGs. For a JFK-only build of the pipeline, run `Rscript --vanilla scripts/build_weather.R jfk`. It writes to `outputs/weather_jfk/`.

The full build validates JFK before processing the other airports. It uses the BTS archive checksums and, if an archive is absent, downloads it from the source URL in `outputs/annual/data_manifest.csv`. IEM downloads are cached under `data/weather_cache/`. To refresh them, move that cache aside before rebuilding. The downloaded observations may change if IEM revises its historical archive. The coverage table records the request URLs and response checksums.

| File in `outputs/weather/` | Contents |
|---|---|
| `weather_period_counts.csv.gz` | Matched counts by date, airport, period, weather category and potential de-icing status |
| `linked_flights/2025-MM.csv.gz` | Eligible flight rows with outcome flags, scheduled and matched UTC times, weather classification and match status. Month and `bts_row` identify a row in the original BTS CSV. Origin and matched UTC time link to the cleaned observations flagged `selected_for_matching`. |
| `observations.csv.gz` | Cleaned ASOS reports, including original codes and METAR, trace flags, UTC timestamps and classifications |
| `model_counts.csv.gz` | Valid-arrival and late-arrival counts grouped for the adjusted model |
| `station_coverage.csv`, `jfk_validation.csv` | Station mapping, archive coverage, field-level missingness, source hashes and JFK validation counts |
| `match_counts.csv.gz`, `match_age.csv.gz`, `flight_exclusions.csv.gz` | Matching, observation age and eligibility audits |
| `period_rates.csv`, `risk_differences.csv`, `adjusted.csv`, `model_summary.csv`, `airport_rates.csv`, `winter_rates.csv` | Results displayed on the page |

The raw IEM cache, cleaned observation archive, linked flight files and model input are generated locally and ignored by Git. The summary tables used to render the page are included on the branch.
