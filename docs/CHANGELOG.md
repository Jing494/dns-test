# 📜 变更记录（Changelog）

> 完整轮次变更历史（从第 46 轮起有 git 提交可追溯；更早轮次为仓库建立前的开发记录）。

## 版本对应速查（双轨制：日期式 vYYYY.MM.N ↔ 语义式 vX.Y）

| 日期式版本 | 语义式版本 |
|-----------|-----------|
| v2026.10.1 | v1.24（IPv6 DNS 判不可达修复 + Android/Termux 当前DNS与切换建议） |
| v2026.09.5 | v1.23（取分纯函数化 + CI 真出包 + 插件参数透传） |
| v2026.09.4 | v1.22（报告模板去重 + 计数/竞态小修） |
| v2026.09.3 | v1.21（compare 契约 + 取分解耦 + 性能） |
| v2026.09.2 | v1.20（入口交互 + DNS 管理） |
| v2026.09.1 | v1.19（数据安全 + 解析健壮性） |
| v2026.08.31 | v1.18（修复） |
| v2026.08.30 | v1.18（修复） |
| v2026.08.29 | v1.18（补丁） |
| v2026.08.28 | v1.18（补丁） |
| v2026.08.27 | v1.18（补丁） |
| v2026.08.26 | v1.18 |
| v2026.08.25 | v1.16（补丁） |
| v2026.08.24 | v1.16（补丁） |
| v2026.08.23 | v1.16 |
| v2026.08.22 | v1.15 |
| v2026.08.21 | v1.14 |
| v2026.08.20 | v1.13 |
| v2026.08.19 | v1.12 |
| v2026.08.18 | v1.11 |
| v2026.08.17 | v1.10 |
| v2026.08.16 | v1.9 |
| v2026.08.15 | v1.8 |
| v2026.08.11 | v1.7.1 |
| v2026.08.10 | v1.7.0 |
| v2026.08.9  | v1.7.0 |
| v2026.08.8  | v1.6.2 |
| v2026.08.7  | v1.6.1 |
| v2026.08.6  | v1.6 |
| v2026.08.5  | v1.5.3 |
| v2026.08.3  | v1.5.1 |
| v2026.08.2  | v1.5 |

> 注：① `v2026.08.9` 与 `v2026.08.10` 历史上均标记为 `v1.7.0`（版本管理疏漏，未影响代码与下载名），当前实际版本 **v1.7.1 = v2026.08.11**；② 早期 `v2026.08.8/.9` 等日期式版本号未加前导零，为历史遗留，与 git tag / 下载文件名保持一致，未改动。


- 2026-12-12（第一百一十一轮）：**对齐与自诊修复轮：终端表格/边框按显示宽度对齐（中文导致列错位）、doctor 支持自定义数据目录并真正隔离损坏 JSON、依赖缺失提示按工具分列（lib/core.sh / compare.sh / trends.sh / doctor.sh / smoke_test.sh / 文档，发布 v2026.12.1，语义版 v1.24 不变）**
  - **中文导致终端表格整体错位（UI 正确性 bug，影响所有含中文的输出）**：`printf "%-42s"` 在 C locale 下按**字节**补齐，而框线宽度以**列（cell）**计。中文每字 3 字节却只占 2 列，于是「223.5.5.5·阿里DNS-v4-1」（25 字节/22 列）只补到 39 列，同表纯 ASCII 行补到 42 列 → 评分/延迟/稳定性三列全部错位；`print_header` 的 `%-76s` 同理会把 78 列的右框线画到 67 列。修法：新增 `disp_width`（perl `\p{EastAsianWidth=Wide|Fullwidth}` 逐字计列）与 `pad_disp`（按列补齐），`print_header`、compare 对比表、trends 趋势表、完成框全部改走该函数。实测修复前表格行宽 `78/74/77` 不一，修复后 **5 行恒为 78 列**。
  - **doctor.sh 忽略 `COMPARE_RESULTS_DIR` / `TRENDS_DIR`（文档承诺与实际不符）**：README、AI_GUIDE、CODE_WIKI 均把这两个环境变量列为「数据源/产物目录」配置项，`trends.sh` 与全部测试也确实支持，但 `doctor.sh` 仍硬编码 `results/`。后果：用户自定义数据目录后，`doctor` 检查的是**另一个空目录**并误报「暂无采集数据」，`--fix` 也把一个字都不存在的损坏文件"隔离"失败（实测：创建了 `quarantine/` 却没有任何文件被移动）。修法：doctor 内引入 `R_DIR`/`T_DIR`（同样支持环境变量覆盖），数据健康检查、目录可写、`--fix` 建目录与隔离全部改用它们；实测自定义目录下损坏 JSON 现能真正移入 `quarantine/`。
  - **依赖缺失提示张冠李戴**：依赖检查循环里所有缺失项都套用同一句「dig=dnsutils/bind-utils；ping=iputils-ping/inetutils」。缺 `cut`/`sort`/`awk` 时，用户按提示装 dnsutils 并不能解决问题。修法：按工具给出各自的包名（`cut|sort|head|tail|awk|sed|grep` → coreutils/gawk/sed/grep，dig 与 ping 各自独立）。
  - **smoke_test.sh 缺 `--help`**：其余 10 个脚本均支持 `-h/--help` 且打印用法后退出，唯独冒烟测试把 `--help` 当成普通参数、直接开跑全套测试（用户想查用法却触发 3 分钟网络测试）。修法：补齐 `-h/--help` 分支，与其余脚本行为一致。
  - 验证：`shellcheck -S warning` 全脚本 0 告警；单测 10/10（含 424 用例）、冒烟 25/25、`verify.sh` 7/7 全绿；对比表/趋势表/标题框/完成框实测宽度均为 78 列。
- 2026-10-03（第一百一十轮）：**IPv6 修复轮：`dig_target` 给 v6 加方括号导致所有 IPv6 DNS 被判"不可达"（真机才暴露）；顺带补上 Android/Termux 的当前 DNS 检测与切换建议（lib/core.sh / compare.sh / tools/network/doh_dot_check.sh / tests/03 / tests/04 / tests/05 / tests/06 / verify.sh / smoke.yml / 文档，发布 v2026.10.1，语义版 v1.24）**
  - **IPv6 DNS 全线误判"不可达"（本轮起点，真机实测复现）**：`dig_target` 自引入起就给 IPv6 地址加方括号（注释理由是"避免 dig 解析歧义"），但 dig 的 `@server` 只接受**裸地址或主机名**——同一台机器实测：
    `dig "@[240e:52:4800::8888]" www.baidu.com` → `dig: couldn't get address for '[240e:52:4800::8888]': not found`（rc=1）
    `dig "@240e:52:4800::8888"  www.baidu.com` → 正常应答（rc=0）
    后果：`dns_health_check` 对**所有** IPv6 DNS 恒判不可达 → 主入口/lite/full/compare/预设组全部跳过 v6 DNS。默认组首个地址就是 v6，实测 `printf '0\n' | bash dns-test.sh`（非交互跑默认组）只打印「DNS不可达（预检失败），已跳过该DNS」并以**退出码 2** 结束；`smoke_test.sh` 结尾推荐用户执行的示例（`bash full.sh 240e:52:4800::8888 0`）同样必挂。CI 抓不到：tests/03 只断言字符串形态，其余测试用 IPv4 或 mock dig。
    修法：`dig_target` 改为原样透传（方括号只在 URI/DoH 场景有意义）。tests/03 的 IPv6 断言改为"不加方括号"，并新增**第 5 条 dig 语法自检**：用不可路由文档前缀 `2001:db8::1` 触发 dig 的 server 解析路径，断言不得出现 `couldn't get address`（不需要 IPv6 连通性；无真实 dig 时自动跳过）。tests/05 的 `@server` 回归白名单同步为 `@2400:3200::1`。
    同根问题：`tools/network/doh_dot_check.sh` 的 DoT 分支同样给 IPv6 包了方括号 → **IPv6 DNS 的 DoT 检测恒显示"未提供DoT"（假阴性）**；已改裸地址（DoH 走 URL，方括号保留）。
    修复后实测：`dns_health_check` 对默认组两个 v6 地址返回可达；`bash lite.sh 2400:3200::1 0` → 100%（54/54）；`bash full.sh 2400:3200::1 0` → 97%（76/78）；`bash dns-preset.sh ali lite 2` 正常；`doh_dot_check.sh 240e:52:4800::8888` → DoT ✅（此前恒 ⚠️）。
  - **Android/Termux 下"当前系统 DNS"三级全读不到**：原检测链 scutil(macOS) → resolvectl(systemd) → `/etc/resolv.conf`。Termux 前缀环境里 `/etc` 是只读的 `/system/etc` 且没有 resolv.conf，BIND 系工具（dig/host/nslookup）读的是 `$PREFIX/etc/resolv.conf`——于是 👤 徽章与"当前正在使用，无需切换"提示整体失效（真机报告里连"当前系统DNS"那一行都没有）。
    修法：候选清单改为 `/etc/resolv.conf` + `$PREFIX/etc/resolv.conf` **逐级兜底**（取第一个含 nameserver 的文件；不做并集，免得把 systemd 的 127.0.0.53 stub 之类混进列表）；取址逻辑下沉 `lib/core.sh` 纯函数 `resolv_conf_servers`（容忍行首空白/制表符/行尾注释、排序去重）；新增环境变量 `CUR_DNS_RESOLV_CONFS`（非空即**跳过平台探针**、按该清单取），既给容器/自定义环境一个确定入口，也让 tests/06 能跨平台确定性断言；报告头部新增「来源: <文件路径>」一行。
    修复后实测：`bash compare.sh 223.5.5.5 119.29.29.29` → `👤 当前系统DNS: …（6 个）…` + `来源: …/usr/etc/resolv.conf`，推荐 223.5.5.5 时打出"当前正在使用，无需切换"。
  - **Android 上的切换建议不可执行**：原"通用兜底"给的是 `sudo sh -c 'echo nameserver X > /etc/resolv.conf'`——本机既无 sudo，`/etc` 又是只读 `/system/etc`，照抄必然失败。新增 Android/Termux 分支：`echo 'nameserver X' > "$PREFIX/etc/resolv.conf"`，并附"系统层 DNS 在 设置→网络 里改"与"追加备用而非覆盖"两行注释。
  - **测试套件自身的数据安全加固（本轮审计附带，实测踩到过一次）**：tests/06 用 `cp -a` 备份用户 `results/`+`trends/`，但备份放在 `$STUB`（`mktemp -d`）里 —— 进程被外部强杀（SIGKILL / 超时强杀）时两个 trap 都不执行，真数据留在临时目录、`results/` 里留下本测试的夹具 `compare-20260814-000000.json`，还会被 doctor 当成"已积累 1 份采集数据"、被 trends 当成真实历史。修法：备份改到仓库内**固定路径** `.t06-backup/`（已加入 `.gitignore` 与 `release.sh` 排除），启动时若发现上次遗留的备份就先自动恢复（强杀自愈）；另外"本来没有用户数据"（`*_BAKED=0`）时不再把夹具留在 `results/` 里。tests/10 加两条静态守卫（固定路径 + 自愈逻辑）并同步计数。
  - **顺带修一处 IPv6 展示歧义**：`tools/network/01_port_test.pl` 自定目标打印成 `udp://2400:3200::1:53`（IPv6 不加方括号，端口边界与地址分辨不出）。新增 `fmt_hostport()`（仅展示用，不参与连接），IPv6 输出 `udp://[2400:3200::1]:53`；smoke 第 16 项加一条 IPv6 方括号断言（仍是 1 个检查点）。
  - **测试**：tests/03 4→5（IPv6 不加方括号 + dig 语法自检）；tests/04 33→39（`resolv_conf_servers` 六条：提取去重/制表符/脏行/IPv6/缺文件/空参数）；tests/05 白名单同步；tests/06 130→137（Android/Termux：指定来源生效、来源标注、跳过平台探针、默认候选静态守卫、切换建议三分支）；tests/10 15→17（备份固定路径 + 强杀自愈守卫）；总单测 408→424
  - **文档**：CODE_WIKI §5.2 补 `resolv_conf_servers`、环境变量表补 `CUR_DNS_RESOLV_CONFS`、§4.1 compare 行补逐级兜底与分支口径；README/AI_GUIDE/SANDBOX_GUIDE/CONTRIBUTING/verify.sh/smoke.yml 计数与描述同步；版本升 `v2026.10.1 = v1.24`
- 2026-09-13（第一百零九轮）：**收尾轮：取分兜底路径纯函数化（终于可测）、CI 加"真出包"门禁、trends 解析再压一层子进程、插件参数透传（lib/core.sh / compare.sh / trends.sh / lib/plugins.sh / tools/manifest.sh / dns-test.sh / smoke.yml / tests/02 / tests/04 / tests/06 / 文档，发布 v2026.09.5，语义版 v1.23）**
  - **取分双路径下沉为纯函数 `parse_test_output`**（core.sh）：上一轮只能给兜底路径加静态守卫（要人工构造旧版 lite/full 才能跑通，等于没测）。现在主路径（`--emit-kv` 契约行）与兜底路径（旧版中文文案）都由同一纯函数处理，tests/04 直接喂样本断言：KV 取分、旧版文案兜底、KV 优先于文案、垃圾输入输出空字段。tests/06 的 2 条静态守卫随之撤掉。
  - **CI 新增 `release.sh` 真出包门禁**：此前 CI 只跑过 release.sh 的参数分支（--help/非法版本），打包这条路径本地与 CI 都没跑过 —— 而它恰好是"沙箱里 tar/gzip 坏掉、包是 0 字节却没人发现"的地方。现在在干净 checkout 里真打一次包，并断言包非空、条目数 > 50、设备专用 `env.sh` 未混入。
  - **trends 解析再压一层**：原先每个文件除了 1 次 awk 解析，还要 3 条 `grep`（捞 timestamp / mode / `"addr"` 键数）。现在同一支 awk 一次吐出 `#TS/#MODE/#ADDRKEYS` 元信息行（在 BEGIN 里读入整文件；注意 awk 命令行上的 `FILE=…` 赋值在 BEGIN 前不生效，必须走 `ARGV[1]`）+ 全部记录行，扫描循环内联消费元信息。**同夹具（60 文件/120 记录）背靠背各 3 次：5270~6113ms → 4583~4729ms（约 -15~20%）**，叠加上一轮的 -10~15% 与更早的解析器改造。
  - **插件参数透传（注册表新增第 7 字段 `P_OPTS`）**：此前 1-10 号插件一律忽略命令行选项（运行时提示），导致 `carrier_epdg` 这类"参数就是非 DNS 词"的插件只能走提示符。现在 `P_OPTS=1` 的插件由入口把命令行额外参数原样透传（实测 `bash dns-test.sh all` → 菜单 2→4 → 打印「透传插件参数: all」并直跑）；其余插件保持"提示忽略"。当前只有 `carrier_epdg` 标注（端口测试的参数含 IP，会被入口当成 DNS，故仍走提示符 —— 这是设计取舍，已记录）。
  - **测试**：tests/02 9→14（P_OPTS 解析、`plugin_accepts_opts` 三种编号）；tests/04 29→33（`parse_test_output` 四条路径）；tests/06 132→130（撤掉被纯函数断言取代的 2 条静态守卫）；总单测 401→408
  - **文档**：CODE_WIKI §5.3 参数策略「三态」→「四态」并补 `plugin_accepts_opts`、§7.1 注册表字段表补 `P_OPTS`；计数 401→408；版本升 `v2026.09.5 = v1.23`
- 2026-09-13（第一百零八轮）：**重构轮：三份报告共享展示事实（消除三处派生逻辑）+ 实测项数上报告 + `--keep` 不再误删并发写入的 JSON（compare.sh / tests/06 / verify.sh / smoke.yml / 文档，发布 v2026.09.4，语义版 v1.22）**
  - **三份报告的派生逻辑收敛到一处**：文本/HTML/MD 原先各写一遍「提供商标签拼接 / 评分与稳定性显示 / 延迟+抖动 / 当前系统 DNS 判定 / HTML 徽章配色」，改一处口径要同时改三处、极易漂移。新增 `compute_show_facts`（填充 `LBL/SV/TV/DV/DVM/CUR/UNREACH/BCLS/DCLS/TCLS`），三个渲染循环只保留各自的标记语言。重构过程中被 e2e 抓出一处真实差异并修正：文本用「56±12」而 HTML/MD 用「76ms±4」（抖动在单位之后），故事实里同时保留 `DV[]`（文本写法）与 `DVM[]`（HTML/MD 写法），输出与原实现逐字一致。
  - **项数不再只有硬编码 53**：报告 meta（HTML/MD）改用 `--emit-kv` 的实测 `total=`；当实测值与配置估算值不同时，终端补一行提示（例：`ℹ️ 本轮实测项数 44（配置估算 53）：项数随 STAB_ROUNDS 变化，逐轮比较评分前请注意分母`）。测试前的表头仍用估算值（此时还没测）。
  - **`--keep` 只清"本会话归属"的 JSON**：原先直接 glob `results/compare-*.json`，采集长跑期间若有人手动跑一次对比，那份新 JSON 会被当成"最老的一份"清掉。改为会话开始时取基线快照、每轮再把本轮新写出的文件纳入"本会话归属"，`--keep` 只在归属集合里淘汰最老的；既有 4 条 `--keep` 断言（清理份数/留存份数）语义不变。
  - **取分双路径加静态守卫**：主路径（KV 契约行）与兜底路径（旧版文案兼容）在 tests/06 各加一条守卫断言 —— 兜底路径需要人工构造旧版子脚本才能跑通，静态守卫可防止某次重构把任一条悄悄删掉。
  - **测试**：tests/06 130→132；总单测 399→401
  - **文档**：CODE_WIKI §4.1 compare 行补「三份报告共享 `compute_show_facts`」与兜底取分说明；计数 399→401；版本升 `v2026.09.4 = v1.22`
- 2026-09-13（第一百零七轮）：**契约轮：compare `--json` 变纯 JSON、取分与中文文案解耦（新增 `--emit-kv`）、trends 性能与 SVG 兜底、`--vs` 阈值修正（compare.sh / lite.sh / full.sh / lib/core.sh / trends.sh / tests/05 / tests/06 / tests/09 / verify.sh / smoke.yml / CONTRIBUTING / 文档，发布 v2026.09.3，语义版 v1.21）**
  - **compare `--json` 的 stdout 不是纯 JSON**（审计 M1，实测 `json.loads` 报 `line 1 column 1`）：JSON 前后夹着人读文本，`compare.sh --json | jq .` 必然失败。修法：`--json` 时 `exec 3>&1 1>&2` 把人类输出全部改道 stderr，只有最终 JSON 写 fd 3（与 trends.sh 同款技巧）；`SAVE_LOG` 在该模式下自动跳过，且判断改为**逐参数精确匹配**（原先 `case " $* "` 子串匹配会被参数值里的 `--json` 误触发）。
  - **取分与显示文案解耦（本轮风险最高的一条）**：compare 原先从 lite/full 的中文显示文案里 grep `综合评分: N` / `稳定性: N%`（`core.sh:1003/1005/1008`）——**一次文案美化就会让整轮评分静默变 0，而测试无从发现**。修法：lite/full 新增 `--emit-kv`（或 `EMIT_KV=1`）输出契约行 `KV addr=… mode=… score=… stab=… pass=… total=…`，compare 优先解析它（旧版无该行时仍兜底走文案），并把 `items_total` 写进 JSON。
  - **顺带暴露的口径漂移**：`items_total` 首次把这件事实记录下来 —— 测试**项数会随 `STAB_ROUNDS` 变化**（默认 53 / 5 轮 48 / 1 轮 44，因为稳定性项按轮次计分），所以历史评分只有分母一致时才可比。同时在 JSON schema 文档里标注。
  - **compare 报告转义补齐**（审计 M4，trends 上轮已修）：提供商标签可被 `DEFAULT_DNS_NAME_CSV` 覆盖，除表格行外**推荐卡**（`_rec_best`）也在未转义内插；实测 `<img src=x onerror=alert(1)>` 会原样进 `results/report.html`。修法：两处都走 `html_escape`。
  - **trends 性能**：`trend_stats` 的 11 次 `echo|cut` 改为一次 `IFS='|' read`；每记录的下标查找（`raw_idx`）与每数据点的轮次查找（`round_idx`）由命令替换改为内联循环；首/尾样本与 `--vs` 均值也各减掉数条管道。**同一夹具（60 文件/120 记录）与已发布版本背靠背各跑 3 次实测：16.4~17.4s → 14.1~15.8s（约 -10~15%）**，叠加上一轮解析器改造（当时实测 -38%）。
  - **trends SVG 脏数据兜底**（审计 P2-1）：Y 轴极值原先不跳空值、y 坐标不裁剪，实测某点 `y=11840` 而 viewBox 高 200。修法：极值只统计整数样本、非整数值的点跳过、y 夹进绘图区。
  - **`--vs` 占优阈值修正**：原先 `[ wins -gt $((duel_n*2/3)) ]` 向下取整，会把 3 局 2:1（66.7%）判成"势均力敌"（只有 3:0 才算）。改为整数比较 `wins*3 >= duel_n*2`，并保留"胜场须多于对方"的约束；tests/06 的对应断言从"势均力敌"改为"2:1 占优"，另加 2 局 1:1 仍判势均力敌的下界用例。
  - **测试**：tests/05 13→17（`--emit-kv` 契约行格式、与显示文案口径一致、默认不输出）；tests/06 125→130（`--json` 纯 JSON、`items_total`、标签转义、SVG 坐标不越界、`--vs` 阈值两侧）；tests/09 93→94（参数值含 `--json` 不再误跳过日志）；总单测 389→399
  - **文档**：compare 行补 `--json` 契约与取分方式；环境变量表补 `EMIT_KV`；§11.1 schema 补 `dns[].items_total` 并注明分母随 `STAB_ROUNDS` 漂移；CONTRIBUTING 的 tests 树改为指针（原先只列 01/02，与十个测试文件早已不符）；计数 389→399；版本升 `v2026.09.3 = v1.21`
- 2026-09-13（第一百零六轮）：**入口交互轮：主菜单 3 改为「DNS 管理」+ 分支继承已传 DNS，修掉三处"传了参数却要重填/被丢弃"的割裂（dns-test.sh / lib/core.sh / tests/04 / tests/06 / tests/09 / verify.sh / smoke.yml / 文档，发布 v2026.09.2，语义版 v1.20）**
  - **割裂点之一：带命令行 DNS 时整个会话无法改 DNS**。主菜单第 3 项（原「切换DNS组」）在 `dns-test.sh <DNS>` 时被整项隐藏，而提示仍写 `请选择(0-3)`；此时输入 3，走的是 `[ "$DNS_FROM_ARG" = "0" ] && select_dns_group` —— 判定失败直接短路，**既没执行也没报"无效选项"**，画面原地重绘（pty 实测）。修法：第 3 项恒显示，改为 **DNS 管理**子菜单：追加手工输入 / 追加预设组（保留现有）/ 替换为预设组 / 删除某个 / 清空 / 恢复默认；列表项用 `[n]`、操作用 `n.`，避免两套编号混淆。
  - **割裂点之二：分支要求重填，并把已传的 DNS 丢掉**。pty 实测 `dns-test.sh 8.8.8.8` → 专项 11（compare）：先打印「对比至少需要2个DNS（当前: 8.8.8.8）」，却要你从零重填，回车默认是 `223.5.5.5,119.29.29.29` —— **8.8.8.8 被整个丢弃**，去比两个用户从没提过的地址。修法：已传 DNS 占一个位，默认值变为 `<已传>,<补位对手>`（新增 `dns_partner_default`：挑一个不在列表里的常见公共 DNS），回车即得 8.8.8.8 与 223.5.5.5 的对比；实测输出「未输入，默认对比 8.8.8.8 与 223.5.5.5」。
  - **割裂点之三：trends 静默丢掉位置参数（DNS 过滤）**。`dns-test.sh 223.5.5.5 --since X` → 专项 12 只转发选项，DNS 位置参数被丢弃（不提示、不报错），统计范围悄悄变大（119.29.29.29 也进来了）；`--cron` 更是必然报错「需要至少一个DNS参数」。修法：显式指定过 DNS（`DNS_FROM_ARG=1`）时把列表作为过滤条件一并转发；默认组不过滤，并明确打印「当前为默认组，未作为过滤条件（统计全部历史数据）」。
  - **「指定测试某一个」不再改写会话状态**：原实现把会话级 `DNS_LIST` 永久缩成那一个（且因第 3 项被隐藏而无法回退），与同文件里 >4 截断、插件截断的"仅本次调用"口径自相矛盾。改为只作用于本次 `RUN_LIST`，并提示「本次只测: X（会话 DNS 列表保持不变；要改动请用主菜单 3. DNS 管理）」。
  - **列表逻辑下沉 core.sh 并可单测**：新增 `dns_list_has`/`dns_list_add`/`dns_list_remove`/`dns_list_is_default_group`/`dns_partner_default`（追加自动去重、非法地址拦截、默认组判定），tests/04 **19→29 用例**；入口交互契约用 python3 pty 驱动固化为 tests/09 **F 段（89→93 用例）**：带命令行 DNS 时主菜单仍提供 3. DNS 管理、输入 3 能进子菜单、提示范围与实际可选项一致、compare 继承已传 DNS。
  - **顺带修一处既有的"测试依赖环境状态"**：tests/06 起点没有清空 `results/`，环境里遗留的 `compare-*.json` 会被它的"环比上次"取到而误红（审阅 L5；实测：先跑过入口测试再跑 tests/06 必现）。现于起点清空（备份用的是 `cp`，故不会丢用户数据），并给 tests/09 的入口测试加 `results/` 快照-恢复，测试不再在用户目录留痕。
  - **文档**：`dns-test.sh --help` 补 DNS 管理与 trends 位置参数说明（含 `--cron` 需要 DNS、1-10 号插件忽略命令行选项）；CODE_WIKI §4.1 入口行重写 + §5.2 补 5 个新函数；README/AI_GUIDE/SANDBOX_GUIDE/verify.sh/smoke.yml 单测计数 375→389；版本升 `v2026.09.2 = v1.20`
- 2026-09-13（第一百零五轮）：**数据安全 + 解析健壮性轮：tests/06 不再破坏用户数据、中断语义修正、trends 数据入口换真解析、HTML/JSON 转义收紧、macOS bash 3.2 可移植性（tests/06 / lib/core.sh / lib/trends_lib.sh / compare.sh / trends.sh / verify.sh / smoke.yml / completions / dns-preset.sh / tools/network/doh_dot_check.sh / tests/10 / 文档，发布 v2026.09.1，语义版 v1.19）**
  - **两处真实数据丢失**（本轮起点，实测丢过 `results/` 5 份采集 JSON）：
    - `tests/06_compare_e2e.sh` 用 `mv results → 临时目录` 当备份，且 restore 里**无条件 `rm -rf trends`**（`trends/` 从未被备份）。进程被 SIGKILL 时 EXIT/TERM 两个 trap 都不执行 → 唯一副本留在临时目录、`trends/` 被直接删除。修法：改为 `cp -a` 备份（`results/` 与 `trends/` 都备一份），备份目录**不登记 `TMPDIR_LIST`**（否则会被清理逻辑连带删除），restore 先摘 trap 再恢复。
    - 四个入口脚本（`compare.sh`/`trends.sh`/`full.sh`/`lite.sh`）的 `trap '...cleanup...' EXIT INT TERM` **缺 `exit`**。bash 执行完 INT/TERM 的 trap handler 后会**继续执行后续语句**：临时目录已被清理，后续 `cat "$TMP_PARR/N.out"` 全空 → 该轮结果被记成「不可达」并落盘污染 `results/` 历史数据；Ctrl-C 也停不下来。修法：统一收敛到 `lib/core.sh` 的 `cleanup_tmpdirs` + `install_exit_traps`（INT→130 / TERM→143，先 `trap - EXIT` 防重复清理）。
  - **trends 数据入口「正则当解析器」→ 真解析**：原实现 `grep -oE '"addr": ?"...", ?"score": ?"...", ?"stab": ?"...", ?"delay_ms": ?[0-9]+'` 要求 4 个字段**紧邻、顺序固定、字段间最多一个空格**，于是「字段换行 / 顺序调整 / 中间插入新字段（jitter_ms、loss）」任一都会让整条记录被**静默丢弃**且零告警。实测：三种常见变体下旧解析器解析出 **0 条**，却报「❌ 无可用数据（所有记录均为不可达，或已被 --since/过滤条件排除）」——把解析失败伪装成数据结论。修法：新增 `parse_dns_records`（awk 按键值对扫描，对象边界以 `{` 判定，对顺序/空白/换行/额外字段均不敏感），并新增**解析完整性核对**（文件里 `"addr"` 键数 > 解析记录数即告警并点名文件）。顺带把每记录约 9 个子进程降到 1 个 awk。
  - **HTML 注入**：`trends.sh` 从 JSON 取出的 `addr` **从未校验也从未转义**，直通总览表/单图标题/多DNS图例；供应商标签又可由 `DEFAULT_DNS_NAME_CSV` 控制。实测 `"addr":"<img src=x onerror=alert(1)>"` 原样出现在 `report.html`。修法：`lib/core.sh` 新增 `html_escape`，四处内插统一转义（含 svg 图例）。
  - **`--json` 可输出非法 JSON**：`_num_or_null` 判据是「字符都属于 `[0-9.]`」，放行 `1.2.3`/`.` 并原样当数字发出 → jq/json.loads 失败。修法：收紧为完整数字正则；`period`/`modes`/`addr` 也补 `json_escape`（原先同行 label/trend 转了而它们没转）。
  - **`trends_lib` 首尾差算术**：非数值样本（`85.5`/`1.2.3`/`-`）触发 `arithmetic syntax error` 并让趋势字段变空。修法：两端均为纯整数才算差，否则回落纯斜率判定。
  - **参数校验**：`--week 08` 因 `$((WEEK_N-1))` 八进制解析报错、周对比静默失效 → 改用 `^[1-9][0-9]*$`（与 `--prune`/`--archive-keep`/`--alert` 同口径）；`--limit abc` 让 `tail` 报错、明细静默为空却仍 exit 0 → 补正整数校验。
  - **产物一致性**：`--archive`/`--prune --archive` 打包失败时残留 **0 字节包**（被 `--archive-keep` 计入配额、被 HTML 归档清单当有效包）→ 失败分支补 `rm -f`；`--archive-keep` 按整名排序导致 `full-*`/`prune-*` 前缀先于时间戳比较，实测**保留最老的包、删掉较新的包** → 改按包名内嵌时间戳排序；`--export` 按文件名日期过滤而主扫描按 JSON 内部 timestamp 过滤（实测 `--since` 下报告统计了某份数据、报障包却不含它）→ 改为复用主扫描已过滤的文件清单；`--vs` 地址存在性校验提前到任何产物生成之前，不再留「CSV 已写、报告未写」的半套产物。
  - **compare.sh 健壮性**：`--watch` 子轮 `bash "$0"` 在「带目录的相对路径」调用下（`bash dns-test/compare.sh … --watch`）解析成 `<项目>/dns-test/compare.sh` 而每轮失败，`|| true` 又吞掉失败 → **零数据却报「✅ 已完成 N 轮采集」**（实测旧版 0 份 JSON，新版 1 份）→ 改 `SCRIPT_DIR`+basename 绝对路径，并按退出码区分「2=全部不可达」与「真失败（不计完成）」；`--rounds` 到限区分「采满」与「只跑了次数」（后者 exit 1）；results JSON `.tmp` 半成品登记清理清单、HTML/MD 改原子写；同秒同名 JSON 冲突时才追加 PID；`json_enc` 在 python3 不可用时回退；`source`/`mktemp` 失败即退出；子进程无输出/评分解析失败时打印输出尾部（原先失败信息被封在临时目录又被删，现场只剩「不可达」）。
  - **新增 `tests/10_trends_parse.sh`（15 用例）**：把上述解析容错（顺序调换/插字段/多空格/跨行/同行多对象）、失败可见（告警点名 + 不污染 `--json` stdout）、中断语义（TERM→143 且不继续执行）、`tests/06` 以 `cp` 备份用户数据固化为行为级断言；接入 `verify.sh` 第 3 步与 CI 第 6 步
  - **tests/06 归档段环境自适应**：本机（Termux）`tar` 压缩通道不可用时该段 9 条断言必然误红，现先做 tar 可用性预检，不可用则**整体跳过并打印跳过提示**（CI 上 tar 正常，照常执行）
  - **macOS bash 3.2 可移植性（CI 矩阵实测才发现）**：`$f（含 …` 这种「变量紧跟多字节字符」的写法，在 macOS 自带 bash 3.2 + UTF-8 locale 下会把中文首字节并进变量名（解析成变量名 `f` + 0xEF），于是该变量展开为空、多字节字符被劈掉首字节渲染成替换符 —— CI 实测 trends.sh 的解析告警把文件名整段吞掉，只剩 `��含 "addr" 键 1 个…`；ubuntu 与本机 bash 5 一切正常，只有 macOS 矩阵暴露。修法：全部改为 `${f}` 显式定界；全仓排查出同类写法 6 处（本轮引入 2 处 + 既有隐患 4 处：compare.sh 未知选项提示、dns-preset.sh 非法地址提示、doh_dot_check.sh 未知选项与 curl 失败提示），一次性修完；`tests/10` 增加 D 段静态守卫断言（扫描 `*.sh`/`*.pm` 中 `$name` 紧跟非 ASCII 的写法，跳过注释），已用合成坏样本反向验证可命中
  - **verify.sh 接入 CI 门禁（`--ci` 模式）**：verify.sh 的第 3 步清单与 CI strict 第 6 步清单是两份、需手工同步（新增 tests/09 时就漏过），此前 CI 并不跑 verify.sh，故 verify 自身写错无人发现。新增 `--ci` 模式（= `--strict` + 跳过网络项：第 4 冒烟 / 第 5 compare / 第 7 专项，因这些在 CI 由 smoke 层以 `continue-on-error` 覆盖，放进 strict 层会把 runner 网络波动变成必红 —— 正是当初拆两层要避免的），并在 strict 层末尾加一步 `bash verify.sh --ci`；同时 `tests/10` 增加 E 段接线守卫（`tests/` 下每个文件都必须被 verify.sh 与 smoke.yml 引用），漏接即红
  - **测试**：`tests/10_trends_parse.sh` 12→15 用例（新增 D 段可移植性守卫 + E 段清单接线守卫）；总单测数 372→375；补全词表补 `verify.sh --ci`（bash + zsh）
  - **文档**：README/README.en/SANDBOX_GUIDE/AI_GUIDE/verify.sh/smoke.yml 单测计数 360→375；CODE_WIKI 目录树与测试表补 `tests/10`、§5.2 补 `cleanup_tmpdirs`/`install_exit_traps`/`html_escape` 与 trends 解析器说明；版本升 `v2026.09.1 = v1.19`
- 2026-08-31（第一百零四轮）：**修复轮：perl 脚本 CLI 契约统一 + DNSUtil IPv4 严格校验 + 新增 CLI 契约回归测试（tools/×5 / examples/×4 / lib/DNSUtil.pm / lib/core.sh / compare.sh / doctor.sh / dns-test.sh / doh_dot_check.sh / tests/01 / tests/09 / verify.sh / smoke.yml / 文档，发布 v2026.08.31，语义版 v1.18 不变）**

  - **perl 脚本 CLI 契约统一**（逐脚本实测发现）：`tools/` 下 5 个脚本（vowifi×4 + network×1）**完全没有** `-h/--help` 处理且不拒绝未知选项——`perl tools/vowifi/01_resolve_vowifi.pl --help` 会把 `--help` 当 DNS 地址去解析，`carrier_epdg.pl --help` 报「未知运营商: --help」；`examples/` 下 4 个虽有 `--help` 但**只看 `$ARGV[0]`**，`perl examples/01_dns_query.pl 8.8.8.8 --help` 会把 `--help` 当第 2 个 DNS 静默吞掉。修法：9 个脚本统一为「扫描全部参数 → `-h/--help` 任意位置打印用法 exit 0；其余 `-` 开头明确拒绝 exit 1」，并保留 `03_test_router_dns.pl` 的 `--` 语义分隔符
  - **DNSUtil IPv4 校验不再委托 inet_aton**（本机实测发现，**CI 不可见**）：`dns_sockaddr` 的 IPv4 分支只做形状检查，范围校验交给 `inet_aton`；而该函数在 bionic(Android) 等 libc 上沿用经典 BSD 宽松语义，本机实测接受 `999.999.999.999` / `256.1.1.1` / `1.2.3` / `1.2.3.4.5` / `0x7f.1` 并全部返回 4 字节——非法地址被当合法地址用，`tests/01` 的「非法 IPv4」子用例长期在本机红（进而 smoke 第 22 项红），而 CI 的 glibc/macOS 上 `inet_aton` 恰好严格故恒绿。修法：改与 bash 侧 `valid_dns_addr` 同规格的严格 0-255 正则，形似 IPv4 即按 IPv4 报错口径处理（不再落到 IPv6 分支报误导信息）；`tests/01` 现有子用例内补 6 组畸形写法断言
  - **lite/full 未知选项误报**（由新测试当场抓出）：`lib/core.sh` 的 `print_dns_list` 把 `-` 开头的选项送进地址校验，`bash lite.sh --zzz-bogus` 报「❌ 非法DNS地址」。修法：校验前先判别 `-` 开头并报「未知选项」（一处修复覆盖 lite/full）
  - **doctor.sh 补 `--version`**：它是 12 个入口里唯一不支持的（项目约定为「统一入口约定」，且本就 source 了 `lib/version.sh`）；用法与未知参数提示一并补全
  - **compare/doh_dot 未知选项误报**：`bash compare.sh --bogus` 报「❌ 非法DNS地址: --bogus」，把选项误判为地址。修法：先判别 `-` 开头报「未知选项」，真实非法地址仍报「非法DNS地址」
  - **dns-test.sh 插件分支补忽略提示**：v2026.08.30 给基础测试分支加了提示但漏了插件分支，选专项插件时命令选项被无声丢弃
  - **新增 `tests/09_cli_contract.sh`（89 用例）**：把 v2026.08.30 的 4 个修复固化为**行为级断言**——12 入口与 9 个 perl 脚本的 `--help`/`--version`/未知选项退出码、`release.sh --help` 不产出垃圾包、`dns-preset` 显式预设胜过 `PRESET_DNS_CSV`（mock dig 离线）、`SAVE_LOG` 覆盖 compare/trends/doctor/verify/lite 且 `trends --json` 跳过、`dns-test --strict` 不被当 DNS 地址；接入 `verify.sh` 第 3 步与 CI 第 6 步。**该文件首轮运行即抓出上面那条 `core.sh` 漏项**
  - **文档**：9 个 perl 脚本用法输出；CODE_WIKI §4.1 补「统一入口约定」、§4.3 补 perl CLI 契约、§4.4 补未知选项拒绝、目录树与测试表补 tests/09；AI_GUIDE 命令表补「查用法」提示 + §8.7 退出码约定**明确适用范围**（仅 bash 测试入口；perl 诊断脚本恒返回 0，成败看文本）；README/README.en/SANDBOX_GUIDE/verify.sh/smoke.yml 单测计数 267→360；install.sh 用法行补 `--help|--version`
  - **补全词表与脚本实支持不一致**（审计续查）：doctor.sh 本轮补了 `--version` 但补全词表未同步；lite/full 一直支持 `--help/--version` 却只补 DNS 词。修法：bash+zsh 双份同步，tests/07 增 2 条模拟 TAB 断言并更新 zsh 既有精确串断言（56→60 用例）
  - **trends 损坏 JSON 静默跳过**（审计续查）：解析用 grep，取不到 timestamp 的文件被静默 continue，全坏时只报「无可用数据（所有记录均为不可达，或已被过滤）」把排障引向错误方向；而项目本有 `doctor.sh --fix` 专治该项。修法：计数并逐条告警 + 指向 `doctor --fix`，归因区分「N 个文件无法解析」与「不可达/被过滤」；告警显式走 stderr 以免污染 `--json` 的 stdout 契约
  - **CI 两轮红的根因与修复**（macos-latest 专项）：① 新增 tests/09 用了 19 处 `timeout`，而 macOS 无该命令（coreutils 才有）→ 断言 rc=127；接入 `lib/compat.sh` 后暴出更深的问题：② compat 的 `timeout` 兼容函数把 watcher `( sleep N; kill ... ) &` 放在后台，**它继承了调用方的 stdout 管道**，于是 `out=$(timeout N cmd)` 必须等 sleep 结束才返回——每次捕获被拖满 N 秒，macOS strict 从 46s 涨到 >596s 并顶爆 10 分钟 job 上限被取消。修法：tests/09 改为**零 timeout 依赖**（需地址的场景注入 mock dig，全离线），并把 compat 的 watcher stdio 重定向掉（`>/dev/null 2>&1`），根治该类问题；tests/09 增 C6 守卫（用 `command()` 覆盖强制走 compat 分支，计时断言 `$(...)` 即时返回，已实测可抓住回归）
  - **回归**：本机 shellcheck 0.11.0 全仓 **0 告警**；单测 01(18)/02(9)/03(4)/04(19)/05(13)/07(60)/08(23)/09(89) 全绿 + 06 在沙箱 116/125（归档 9 项受 GNU tar 缺陷限制，CI 不受影响）+ smoke 25/25；CI 双平台（ubuntu/macOS）strict + smoke 全绿
- 2026-08-30（第一百零三轮）：**修复轮：release.sh 参数校验 + dns-test.sh 选项透传 + dns-preset.sh 优先级倒置 + SAVE_LOG 统一 + shell 补全 6→11（release.sh / dns-test.sh / dns-preset.sh / lib/compat.sh / lite.sh / full.sh / compare.sh / trends.sh / doctor.sh / verify.sh / completions×2 / tests/07 / 全量文档，发布 v2026.08.30，语义版 v1.18 不变）**
  - **release.sh 参数校验**（实测发现）：任何参数都被无条件当版本号，`bash release.sh --help` 会打出 `dns-test---help.tar.gz`（0 字节）并报 `gzip: not gzip` / tar 错误——误敲一个参数即污染发布产物。修法：补 `-h/--help/--version` 与参数个数校验，版本号按双轨制白名单（`vYYYY.MM.N` / `vX.Y`）校验，不符即 exit 1
  - **dns-test.sh 选项透传**（代码审查发现）：`run_prof` 内三处调用硬编码（`trends.sh --html` / `verify.sh` / `compare.sh` 不含 `--html`），交互路径永远拿不到报告类选项，用户只能退出菜单手敲完整命令；且未知 flag 被当 DNS 地址报「非法DNS地址: --strict」，误导性强。修法：按 `valid_dns_addr` 把参数切分为 DNS 与透传选项（不维护路由表，避免子脚本演进时漂移），三处专项调用均转发；未识别选项改为明确提示
  - **dns-preset.sh 优先级倒置**（实测发现）：CODE_WIKI 明确声明「命令行参数 > 环境变量 > 默认值」，但 `PRESET_DNS_CSV` 无条件压过位置参数——`PRESET_DNS_CSV=8.8.8.8 bash dns-preset.sh ali lite 0` 实测测的是 8.8.8.8，`ali` 被静默忽略。修法：环境变量仅在未显式给出预设组时生效（空串视为未给出）
  - **SAVE_LOG 覆盖不全**（实测发现）：此前只在 lite.sh / full.sh 各写一份内联实现（两份副本），compare/trends/doctor/verify 完全不认，而 CODE_WIKI §6.3 将其列为全局环境变量。修法：收敛为 `lib/compat.sh` 的 `save_log_init`，7 个入口统一调用；落点选 compat.sh 而非 core.sh，因 doctor.sh 刻意不 source core.sh（core.sh 缺 dig/perl 会 exit 1，正是 doctor 要诊断的场景）；`trends.sh --json` 显式跳过——该实现会把 stderr 并入 stdout，会破坏 jq/Grafana 消费的 stdout 契约
  - **shell 补全 6→11**（实测发现）：补全只注册 compare/trends/doctor/dns-test/lite/full 六个，而 verify.sh（`--strict`）、install.sh（`--smoke/--all/--completions`）、dns-preset.sh（预设组/lite|full/索引）、release.sh、smoke_test.sh 都是正经入口，无补全只能手打参数。修法：bash+zsh 双份补齐 11 脚本，各 flag 集抽成变量集中定义（dns-test.sh 并集直接复用）；顺修 `script` 取值未去目录前缀导致 `./compare.sh` 补全静默失效（zsh 侧原本已正确）
  - **测试**：tests/07 49→56 用例（注册断言由「只查 3 个脚本」加强为全 11 个，新增 verify/install/dns-preset/release/带路径 5 组模拟 TAB）；总单测数 260→267
  - **文档同步**：README（版本徽章/最新版本段/冒烟项数/单测计数 260→267）、CODE_WIKI（版本、completions 6→11、smoke 24 项→24 项/25 检查点、tests/07 56、§6.3 SAVE_LOG 与 PRESET_DNS_CSV 说明、4.1 表 dns-test/release/dns-preset 行）、AI_GUIDE（冒烟口径、06 124→125、07 49→56、命令映射表补 release.sh 与选项透传）、FAQ / SANDBOX_GUIDE / CONTRIBUTING / README.en.md / install.sh / verify.sh 冒烟口径统一
  - **回归**：单测 01(18)/02(9)/03(4)/04(19)/05(13)/06(125)/07(56)/08(23) 全绿（06 在无 python3 且 tar→gzip 受限沙箱下 9 项已知环境性失败，与 CI 无关）+ smoke 25 检查点全绿
- 2026-08-29（第一百零二轮）：**补丁轮：verify.sh 冒烟判定硬编码修复 + tests/07 PATH 剥离清单补齐 + trends --since/--until 日期语义校验（verify.sh / tests/07_doctor.sh / trends.sh / tests/06，发布 v2026.08.29，语义版 v1.18 不变）**
  - **verify.sh 冒烟判定硬编码修复**（真实环境实测发现）：smoke 结果行是 `N 通过 / 0 失败`（N=25：24 编号项+2.5 full 子项），verify.sh 却 grep 死 `"24 通过 / 0 失败"`——smoke 项数从 24→25 时未同步，**冒烟永远误报红**；且 CI（smoke.yml）不跑 verify.sh，问题一直未暴露。修法：改 grep `"通过 / 0 失败"` 不硬编码数字（附注释说明历史教训），根治此类漂移
  - **tests/07 PATH 剥离清单补齐**（无 dig/perl 沙箱实测复现）：NOPATH 清单缺 `dirname`/`mv`，doctor.sh 第 13 行就 `dirname: command not found` 退出——"缺 dig/ping 被点名"两个用例实际测的是"缺 dirname"，测试目标失效（47/49 失败暴露）。补入后 49/49 全绿
  - **trends --since/--until 日期语义校验**（实测发现）：原校验只查形状（`^[0-9]{4}-[0-9]{2}-[0-9]{2}$`），`--since 2026-13-99`（13 月/99 日）形状合法但语义非法，静默过滤出"无可用数据"误导排障。修法：加月份 01-12/日期 01-31 基本范围校验（不追求闰年/大小月精确日历），与其余参数校验口径一致；tests/06 +1 断言（124→125，总数 259→260）
  - **回归**：本机（无 dig/perl/python3 沙箱）shellcheck 0.11.0 全仓 0 告警（与 CI 同口径）；单测 02/03/04/05/07(49)/08 全绿 + 06 125 用例（归档 10 项受沙箱 tar→gzip 限制，CI 不受影响）
- 2026-08-28（第一百零一轮）：**补丁轮：install.sh 无 sudo 环境健壮性 + 离线单测 stub/TMPDIR 修复（install.sh / tests/05 / tests/06 / tests/07 / tests/08，发布 v2026.08.28，语义版 v1.18 不变）**
  - **install.sh sudo 健壮性**（外部审阅发现）：原 `[ "$(id -u)" -ne 0 ] && SUDO="sudo"` 假设"非 root 必有 sudo"——有包管理器但无 sudo 的环境（Android/proot/容器）会打一串 `sudo: command not found` 再以"可能需 sudo 权限"误导收场。修法：`command -v sudo` 存在才加前缀；非 root 无 sudo 且确需安装时提前拦截，按包管理器给全手动命令 + "root 运行/先装 sudo"三种方案
  - **tests/05 stub PATH 一次性赋值修复**（外部审阅发现，无 dig/perl 环境实测复现）：`PATH="$STUB:$PATH" source lib/core.sh` 的赋值在非 POSIX bash 下不持久化，后续子 shell（STAB_ROUNDS 空串用例）拿不到 stub PATH，该用例必失败；改独立一行赋值（与 tests/03/04 同款）——无 dig/perl 环境 13/13 全绿
  - **tests/08 端到端冒烟 stub 兜底**（同上实测复现）：`bash trends.sh --json` 会 source core.sh（dig/perl 前置检查），无 dig/perl 环境 4 项断言必失败；测试头部补最小 stub（同 tests/04 策略）——无依赖环境 23/23 全绿
  - **tests/06 stub + TMPDIR 化**（同上实测复现）：compare.sh 会 source core.sh，缺 perl stub 时 124 用例全量失败，补最小 stub；另 20+ 处硬编码 `/tmp` 改 `${TMPDIR:-/tmp}`（沙箱/受限环境 /tmp 只读即挂，与 core.sh 自身 mktemp 惯例一致）——无依赖环境 114/124（余 10 项为本机无 python3（JSON 校验）且 tar→gzip 子进程受限（归档/export 断言），CI 双平台不受影响）
  - **tests/07 TMPDIR 化**：硬编码 `/tmp` 改 `${TMPDIR:-/tmp}`（一致性；dig/ping 依赖为设计使然，CI 已装 dnsutils/iputils-ping）
  - **回归**：本机（无 dig/perl/python3）单测 02/03/04/05/08 全绿 + 06 114/124；install.sh --help/--version/未知参数/无 sudo 拦截四路径实测正确；CI（ubuntu/macOS）行为零变化
- 2026-08-27（第一百轮）：**文档修正轮：CODE_WIKI file:// 链接改相对路径 + §3 用例数对齐 + README.en 冒烟项数统一（docs/CODE_WIKI.md / README.en.md / README.md / lib/version.sh，发布 v2026.08.27，语义版 v1.18 不变）**
  - **CODE_WIKI 43 处 `file:///workspace/...` 链接改相对路径**（外部审阅发现）：原链接指向沙箱绝对路径，GitHub 渲染后任何查看者点击即失效（指向本机不存在的 /workspace）；统一改 `../xxx` 相对路径（CODE_WIKI 位于 docs/，`../` 即仓库根），与"目录可自由放置"的定位一致；全量校验 43 处目标均可解析
  - **CODE_WIKI §3 目录树用例数对齐**（自查发现）：tests/04 18→19、tests/05 12→13——与 §8.1 表格、求和行（共 259）及实际断言数一致；此前目录树漏同步 v1.18 轮次的两处计数，与"权威单一来源"宣言自相矛盾
  - **README.en.md 冒烟项数统一为 24**：L31/L48 "25-item"→"24-item"，与 L23 "24 checks" 及中文文档口径一致（沿用"2.5 为 full 子项"的计数裁定）；全仓冒烟项数口径现统一为 24
  - **版本同步**：version.sh / README 徽章+下载链接 / CODE_WIKI 头部与版本节 → v2026.08.27
  - **回归**：纯文档改动零代码变更；markdown 链接全量校验无失效，用例数口径与运行结果一致
- 2026-08-26（第九十九轮）：**加固轮：突变检测前值0ms除零 + --since/--until locale 无关化 + inet_pton_ipv6 冒号形状预检 + 全面体检（代码7项+文档8项）（trends.sh / compare.sh / lib/DNSUtil.pm / lib/core.sh / tools/network/ ×2 / tests/01,04,05,06 / verify.sh / smoke.yml / docs，发布 v2026.08.26，语义版 v1.18）**
  - **突变检测除零守卫**（开放项 #5，本轮判定值得修）：前一轮 delay=0ms 时（本机缓存 DNS 如 127.0.0.53 可真实打出 0ms），awk `$4/prev_d` 除零输出 `inf` 倍数（"为上轮inf倍"）。修法：判定条件加 `prev_d>0`——0ms 为基线的倍数本就无意义，直接不计突增，语义更严谨
  - **--since/--until locale 无关化**（开放项 #4，本轮判定值得修）：`[[ "$ts" < "$SINCE" ]]` 用完整时间戳参与 locale 敏感比较；改为与 --until 同口径的 `YYYY-MM-DD` 日期前缀比较（`${ts:0:10}`），纯 ASCII 前缀在任何 collation 下排序一致。对合法数据行为零变化（含两端日期语义不变，边界用例锁定）
  - **`inet_pton_ipv6` 冒号形状预检**（开放项 #6，同版追加）：原实现 `split(/::/)` 会把 `:::` 吞成 `::`、悬空单冒号段（`:1::2`、`1::2:`、`1:...:8:`）静默置 0——畸形写法被宽容解析成正确地址值。修法：入口两行形状预检（`:::`/两处 `::`/首尾悬空单冒号一律 undef），与 bash 侧 `valid_ipv6_addr` 的严格口径对齐（此前 bash 拒绝、perl 宽容，两端口径不一致）；tests/01 同 subtest +6 断言（:::/1:::2/两处::/首尾悬空/全展开尾冒号）；开发插曲：首版 `:[^:]$` 误杀 `1::2` 正常段尾（8 合法地址全红），改 `[^:]:$` 后双向形状表验证通过。工具侧确认无副本（tools/ 各 .pl 均 `use DNSUtil` 单一来源）
  - **开放项复核结论**：#7（run_common_tests 体量）维持（457 行核心采集引擎重构风险配不上纯可读性收益）；trend_stats 的 `s/NR` 均值经查有 `n_ok<1` 早退保护，无除零风险（本轮排查确认，未改）
  - **tests/06 扩至 124 用例（+3）**：前值 0ms 不出 inf 倍数、前值 0ms 不计突增、`--since` 当日边界含当日（独立夹具，不污染周对比断言）
  - **同步**：verify.sh / smoke.yml / CODE_WIKI 数量标签 121→124；版本落盘 v2026.08.26 / v1.18
  - **语义版定名说明**：本轮发布初标 `v1.16A`，定稿时改为 **`v1.18`**（A 后缀易被误解为 alpha/不稳定版；v1.17 跳过以明示这不是 v1.16 的纯补丁、而是含十项修复的加固版）。README/CODE_WIKI/version.sh 同步定名，Release 标题随改
  - **同版追加·全面体检轮**（代码 7 项 + 文档 8 项，双代理扫描 + 逐项人工核实）：
    - **UDP 端口测试 0 字节误判**（[tools/network/01_port_test.pl]）：`send($sock,"",0,...)` 发空包成功返回 `0`（defined 但为假），原 `if (!$sent)` 永远走"发送失败"——UDP 分支功能性失效且被 CI 漏检（smoke/verify 只 grep 标题行）。改 `!defined $sent`
    - **trends 无 trap**：`--export` 的 `EXP_STAGE` 仅正常路径清理，Ctrl-C/异常退出泄漏到 /tmp。补 EXIT/INT/TERM trap（与 lite/compare 同款）+ EXP_STAGE 注册 TMPDIR_LIST
    - **无 curl 时 IPv6 端口探测假阴性**（[tools/network/doh_dot_check.sh]）：bash `/dev/tcp` 不支持 IPv6 字面值（冒号被当分隔符），无 curl 环境对 IPv6 DNS 恒报"443不可达"。改跳过并提示限制
    - **compare JSON 并发半截读**：`> "$JF"` 直接截断写，trends 同瞬扫描可读到半截文件。改 `.tmp.$$` + 原子 `mv`（同秒双实例互不干扰）
    - **trends 数据目录含空格断裂**：`for f in $FILES` IFS 分词拆断文件名。改 `while IFS= read -r` + 进程替换（不开子 shell，数组累积不失效）
    - **STAB_ROUNDS 空串误判**：`${STAB_ROUNDS+x}` 把空串当显式设置，lite 不减半跑 20 轮。改 `${STAB_ROUNDS:-}` 判非空
    - **bash 侧 `::` 全零地址误拒**：`valid_ipv6_addr` 要求有 `::` 时至少 1 段，`::` 被拒——与 perl 侧 `inet_pton_ipv6`（接受）口径相反。改 0-7 段，双侧对齐
    - **文档 8 处对齐**：README 双徽章/下载链接 v2026.08.24→v2026.08.26、Release 徽章 v1.16→v1.16A；CODE_WIKI 头部+版本节 v1.15/v2026.08.22→当前；README/CODE_WIKI/AI_GUIDE/SANDBOX_GUIDE 四处测试计数（06 119→124、07 45→49、04 18→19、05 12→13、求和 250→259、目录树 5 数→8 数）；README.en.md 冒烟 25→24（历史轮已定调 2.5 为子项）；AI_GUIDE 补 `doctor --fix`/`trends --archive-keep` 示例
    - **新增锁定用例 +2**（tests/04 `::` 全零合法 / tests/05 STAB_ROUNDS 空串视为未设置），总数 257→259
  - **回归**：全量单测 8 套 259 断言通过；过滤与突变均为加守卫/改比较口径，无参数解析、退出码、传参逻辑变动
- 2026-08-25（第九十八轮）：**补丁轮：补全词表补齐（doctor --fix / trends --archive-keep）+ release.sh 打包自检升级为门禁（completions/ ×2 / release.sh / tests/07 / smoke.yml / docs，发布 v2026.08.25，语义版 v1.16 不变）**
  - **补全漏 `--fix`**（外部审阅发现）：doctor.sh 支持 `--fix` 但 bash/zsh 补全词表均只有 `--net --cron --help`，用户 TAB 看不到该选项。两文件同步补入
  - **补全漏 `--archive-keep`**（本轮自查发现，审阅清单遗漏项）：trends `--archive-keep N`（v1.16 新参数）在 bash/zsh 的 flag 词表与"成对取值参数"列表均缺失——flag 位补不出、值位会误补 DNS/flag。两文件同步补入（flag 列表 + 取值列表，值位不补 flag）
  - **审阅误报澄清**：zsh 取值参数列表并非少 `--watch --rounds --keep`——实际文件与 bash 完全一致（11 项全），无需改动
  - **release.sh 自检门禁化**（外部审阅发现）："日志/报告应为0 / results目录应为1"原只打印不拦截，异常时照样返回 0 并打印上传命令，可能发布带垃圾的包。现不达标直接 `exit 1`（不打印上传命令，包保留供排查）；计数改 `-eq` 整数比较（免疫 BSD wc/grep -c 前导空格，沿用 tests/06 先例）
  - **tests/07 扩至 49 用例（+4）**：doctor `--f<TAB>` 补出 `--fix`、trends `--archive-k<TAB>` 补出 `--archive-keep`、`--archive-keep` 值位不补 flag、zsh 含 `--fix`/`--archive-keep`；原 zsh 断言 `--net --cron --help` 适配为 `--net --cron --fix --help`
  - **CI（smoke.yml）**：单测数量标签同步 45→49
  - **回归**：全量单测 8 套 254 断言通过；补全仅动词表字符串（补全逻辑/注册/拦截零改动）；release.sh 正常路径 exit 0 + 门禁路径（混入 debug.log 实测）exit 1 双向验证；参数解析/退出码语义零改动
- 2026-08-24（第九十七轮）：**补丁轮：macOS bash 3.2 多字节展开修复 + --open 降级提示 + CI 双平台加固（trends.sh / doctor.sh / lib/core.sh / lib/plugins.sh / install.sh / tests/06 / .github/workflows/smoke.yml，发布 v2026.08.24，语义版 v1.16 不变）**
  - **根因（CI macOS 首跑实证）**：macOS 自带 bash 3.2 在 UTF-8 locale 下，`"$var（"` 中紧跟变量的全角字符首字节（0xEF/0xC2 等）被误并入变量名 → 展开为空/错位。表现：trends 总图标题丢"综合评分对比"、`--vs` 对决行 DNS 标签坏、时间窗倒挂报错插值坏
  - **修法**：全仓 `$var` 后紧跟非 ASCII 字符的插值一律加花括号 `${var}`（trends.sh 7 处 / lib/core.sh 1 / lib/plugins.sh 2 / doctor.sh 10 / install.sh 2）
  - **`--open` 静默降级修复**：xdg-open/wslview 存在但打开失败（无桌面环境，如 SSH/CI）时原为静默，现补降级提示"请手动打开"（open/xdg-open/wslview 三分支全覆盖）
  - **tests/06 归档计数**：改 `-eq` 整数比较（免疫 BSD wc 前导空格；并避开测试内 `tr()` 函数截获系统 `tr -d` 的坑）
  - **CI（smoke.yml）加固**：单测失败打印失败断言上下文（grep ❌ 前后各 1 行，不再盲猜）；失败时上传 UTLOG artifact；双平台矩阵（ubuntu/macos）实证 bash 3.2 兼容
  - **回归**：全量单测 8 套 250 断言双平台通过；参数解析/拦截/退出码语义零改动