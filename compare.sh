#!/bin/bash
# ============================================================================
# 多DNS对比模式（v3：并行 + 延迟中位数/抖动 + 提供商标签 + 结构化JSON + HTML/MD报告）
# 兼容性: bash 3.2+（无关联数组依赖，macOS 默认 bash 可直接运行）
# 用法: bash compare.sh DNS1|预设组 [DNS2 ...] [--html] [--md] [--open] [--no-save] [--json]
#                  [--watch N] [--rounds M] [--keep K]
#   例: bash compare.sh 223.5.5.5 119.29.29.29 222.172.200.68
#       bash compare.sh ali tencent          # 预设组名直接对比（default/ali/tencent/all，可与IP混用）
#       bash compare.sh 223.5.5.5 119.29.29.29 --html   # 生成 results/report.html
#       bash compare.sh 223.5.5.5 119.29.29.29 --open   # 生成HTML并自动在浏览器打开（隐含--html）
#       bash compare.sh 223.5.5.5 --no-save             # 不保存JSON结果
#       bash compare.sh 223.5.5.5 119.29.29.29 --md     # 生成 results/report.md（GitHub/PR友好）
#       bash compare.sh 223.5.5.5 119.29.29.29 --json   # JSON 同时输出到 stdout（管道消费）
#       bash compare.sh 223.5.5.5 119.29.29.29 --watch 30 --html  # 每30分钟采集一轮（Ctrl-C停止）
#       bash compare.sh 223.5.5.5 --watch 30 --rounds 12  # 采集12轮后自动停止（有边界基准）
#       bash compare.sh 223.5.5.5 --watch 30 --keep 200  # JSON只保留最近200份（自动清老）
#   --watch 断点续采: Ctrl-C 中断后重跑同命令自动从上次轮数继续（状态存 results/.compare-watch-state；
#                     跑满 --rounds 或改参数/换DNS 则从头开始）；采集模式的 HTML 报告带 meta refresh 自动刷新
# 环境变量:
#   COMPARE_MAX_CONCURRENCY  lite测试并行数上限（默认3；设1为串行，结果最稳）
# 输出:
#   文本对比表格；--html 生成 results/report.html（响应式，手机可看）；
#   --md 生成 results/report.md；--md/--html 可同时使用
#   --watch N 定时采集：每N分钟跑一轮并落JSON（趋势数据源，Ctrl-C优雅停止）；
#   有上一轮JSON时自动输出环比（Δ评分/Δ延迟），并给出按当前系统的切换命令
#   JSON结果默认保存 results/compare-<时间戳>.json（供历史趋势积累）
# 退出码: 0=完成  1=参数错误  2=全部DNS不可达
# ============================================================================
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd) || exit 1
cd "$SCRIPT_DIR" || exit 1
source lib/core.sh || { echo "❌ 无法加载 lib/core.sh（请确认脚本在项目根目录内、且 lib/ 完整）"; exit 1; }
# 异常退出时统一清理：全部临时目录走 TMPDIR_LIST（含 par_run 自动注册的 PARR_TMPDIR）
# INT/TERM 显式 exit，避免"清理完继续跑"把中断轮写成假的不可达数据（审阅#16；实现见 lib/core.sh）
install_exit_traps

# SAVE_LOG：输出落盘（实现见 lib/compat.sh 的 save_log_init）
# --json 时 stdout 是机器可读契约，跳过日志（save_log_init 会把 stderr 并入 stdout；
# 与 trends.sh --json 同策略）。这里按"参数逐个精确匹配"判断，不用 `case " $* "` 子串匹配
# —— 否则某个参数的值里含 " --json " 就会误跳过日志。
_gen_json_pre=0
for _a in "$@"; do [ "$_a" = "--json" ] && _gen_json_pre=1; done
[ "$_gen_json_pre" = "1" ] || save_log_init "$0"

VERSION="${PROJECT_VERSION}"
GEN_HTML=0
GEN_MD=0
SAVE_JSON=1
MODE="lite"    # lite(默认) / full
# lite默认计分点（无IPv6环境=53；IPv6可用时7b项参与计分=54，环境相关；稳定性lite降轮为10）
LITE_ITEMS="53"

# ---------- 参数解析 ----------
# --watch N / --rounds M / --keep K（定时采集/轮数上限/JSON保留份数）先行剥离：取值参数与自身不进正常解析，剩余存 CLEAN_ARGS 供采集轮回放
WATCH_N=""
ROUNDS_N=""
KEEP_N=""
wnext=0
rnext=0
knext=0
CLEAN_ARGS=()
for a in "$@"; do
  if [ "$wnext" = "1" ]; then
    WATCH_N="$a"; wnext=0; continue
  fi
  if [ "$rnext" = "1" ]; then
    ROUNDS_N="$a"; rnext=0; continue
  fi
  if [ "$knext" = "1" ]; then
    KEEP_N="$a"; knext=0; continue
  fi
  case "$a" in
    --watch)    wnext=1 ;;
    --watch=*)  WATCH_N="${a#--watch=}" ;;
    --rounds)   rnext=1 ;;
    --rounds=*) ROUNDS_N="${a#--rounds=}" ;;
    --keep)     knext=1 ;;
    --keep=*)   KEEP_N="${a#--keep=}" ;;
    *)          CLEAN_ARGS+=("$a") ;;
  esac
done
# --watch/--rounds/--keep 后必须跟正整数值；缺值时 next 标志残留，静默吞掉会跑成"单轮无提示"，必须显式报错
[ "$wnext" = "1" ] && { echo "❌ --watch 缺少分钟数值（例: --watch 30）"; exit 1; }
[ "$rnext" = "1" ] && { echo "❌ --rounds 缺少轮数值（例: --rounds 12）"; exit 1; }
[ "$knext" = "1" ] && { echo "❌ --keep 缺少保留份数（例: --keep 200）"; exit 1; }
DNS_ARGS=()
for a in "${CLEAN_ARGS[@]}"; do
  case "$a" in
    --html)     GEN_HTML=1 ;;
    --md)       GEN_MD=1 ;;
    --open)     GEN_HTML=1; OPEN_REPORT=1 ;;   # --open 隐含 --html（打开的前提是生成）
    --json)     GEN_JSON_OUT=1 ;;              # JSON 落盘同时输出到 stdout（管道消费）
    --full)     MODE="full" ;;
    --no-save)  SAVE_JSON=0 ;;
    --version)
      echo "dns-test ${PROJECT_VERSION} (${PROJECT_RELEASE})"
      exit 0 ;;
    --help|-h)
      echo "用法: bash compare.sh DNS1|预设组 [DNS2 ...] [--html] [--md] [--open] [--full] [--no-save] [--json] [--watch N] [--rounds M] [--keep K]"
      echo "  预设组: default(默认) / ali / tencent / all —— 可与IP混用，展开后自动去重"
      echo "  例: bash compare.sh 223.5.5.5 119.29.29.29 222.172.200.68"
      echo "      bash compare.sh ali tencent               # 直接对比预设组"
      echo "      bash compare.sh 223.5.5.5 119.29.29.29 --html    # 生成 results/report.html"
      echo "      bash compare.sh 223.5.5.5 119.29.29.29 --open    # 生成HTML并自动打开（隐含--html）"
      echo "      bash compare.sh 223.5.5.5 119.29.29.29 --md      # 生成 results/report.md（GitHub/PR友好）"
      echo "      bash compare.sh 223.5.5.5 119.29.29.29 --json    # JSON 同时输出到 stdout（管道消费）"
      echo "      bash compare.sh 223.5.5.5 119.29.29.29 --full    # 用完整版测试(77~78项/DNS)"
      echo "      bash compare.sh 223.5.5.5 119.29.29.29 --watch 30 # 每30分钟采集一轮(Ctrl-C停止,供trends)"
      echo "      bash compare.sh 223.5.5.5 --watch 30 --rounds 12  # 采集12轮后自动停止"
      echo "      bash compare.sh 223.5.5.5 --watch 30 --keep 200   # JSON只保留最近200份（自动清老）"
      echo "      # --watch 断点续采: Ctrl-C 后重跑同命令自动续轮数; 采集模式HTML带自动刷新"
      echo "环境变量: COMPARE_MAX_CONCURRENCY=3  (并行数,1=串行最稳)"
      exit 0 ;;
    *) DNS_ARGS+=("$a") ;;
  esac
done

# ---------- 预设组名展开（default/ali/tencent/all → core.sh 预设地址，可与IP混用后统一校验去重） ----------
PRESET_HIT=0
EXP=()
for a in "${DNS_ARGS[@]}"; do
  case "$a" in
    default|def|yunnan|yn) EXP+=("${DEFAULT_DNS_ADDR[@]}");  PRESET_HIT=1 ;;
    ali|alibaba)           EXP+=("${ALI_DNS_ADDR[@]}");     PRESET_HIT=1 ;;
    tencent|tx|dnspod)     EXP+=("${TENCENT_DNS_ADDR[@]}"); PRESET_HIT=1 ;;
    all)                   EXP+=("${DEFAULT_DNS_ADDR[@]}" "${ALI_DNS_ADDR[@]}" "${TENCENT_DNS_ADDR[@]}"); PRESET_HIT=1 ;;
    *)                     EXP+=("$a") ;;
  esac
done
[ "$PRESET_HIT" = "1" ] && DNS_ARGS=("${EXP[@]}")

# ---------- 校验 + 去重（普通数组线性查重，兼容bash 3.2） ----------
SEEN_LIST=()
UNIQ=()
for d in "${DNS_ARGS[@]}"; do
  # - 开头是选项而非地址：分开报错，避免把选项误判成"非法DNS地址"误导排查
  if [ "${d#-}" != "$d" ]; then
    echo "❌ 未知选项: ${d}（可用 bash compare.sh --help 查看用法）"; exit 1
  fi
  if ! valid_dns_addr "$d"; then
    echo "❌ 非法DNS地址: $d"; exit 1
  fi
  dup=0
  for s in "${SEEN_LIST[@]}"; do [ "$s" = "$d" ] && dup=1; done
  if [ "$dup" = "1" ]; then
    echo "  ⚠️  重复DNS跳过: $d"
  else
    SEEN_LIST+=("$d"); UNIQ+=("$d")
  fi
done
DNS_ARGS=("${UNIQ[@]}")
if [ ${#DNS_ARGS[@]} -eq 0 ]; then
  echo "用法: bash compare.sh DNS1|预设组 [DNS2 ...] [--html] [--md] [--open] [--full] [--no-save] [--json] [--watch N] [--rounds M] [--keep K]"
  echo "  预设组: default(默认) / ali / tencent / all —— 可与IP混用，例: bash compare.sh ali 119.29.29.29"
  exit 1
fi

# ---------- 定时采集模式（--watch N）：每N分钟重放一轮自身，打通 trends.sh 数据源 ----------
# --rounds M / --keep K 仅在采集模式下有意义（限定总轮数 / JSON 保留份数）
if [ -n "$ROUNDS_N" ] && [ -z "$WATCH_N" ]; then
  echo "❌ --rounds 仅与 --watch 搭配使用（例: bash compare.sh 223.5.5.5 --watch 30 --rounds 12）"
  exit 1
fi
if [ -n "$KEEP_N" ] && [ -z "$WATCH_N" ]; then
  echo "❌ --keep 仅与 --watch 搭配使用（例: bash compare.sh 223.5.5.5 --watch 30 --keep 200）"
  exit 1
fi
# --json 输出以落盘为前提：与 --no-save 互斥，忽略 --no-save 并从回放参数物理剔除（防子轮回放又落空）
if [ "${GEN_JSON_OUT:-0}" = "1" ] && [ "$SAVE_JSON" = "0" ]; then
  echo "  ⚠️  --json 需要 JSON 落盘，已忽略 --no-save"
  SAVE_JSON=1
  CA1=()
  for ca in "${CLEAN_ARGS[@]}"; do
    [ "$ca" != "--no-save" ] && CA1+=("$ca")
  done
  CLEAN_ARGS=("${CA1[@]}")
fi
# --json 的 stdout 契约：机器可读 JSON 独占 stdout，其余人类可读输出全部改道 stderr。
# fd 3 = 启动时的原 stdout（只有最终 JSON 写它）。原先 JSON 前后都夹着人读文本，
# `compare.sh --json | jq .` 必然在第一行 parse error（审阅 M1；与 trends.sh 同款 fd 技巧）。
if [ "${GEN_JSON_OUT:-0}" = "1" ]; then
  exec 3>&1 1>&2
fi
if [ -n "$WATCH_N" ]; then
  # 分钟数必须为正整数（与 STAB_ROUNDS 校验同风格）
  if ! [[ "$WATCH_N" =~ ^[1-9][0-9]*$ ]]; then
    echo "❌ --watch 参数必须为正整数分钟数，收到: $WATCH_N"; exit 1
  fi
  if [ -n "$ROUNDS_N" ] && ! [[ "$ROUNDS_N" =~ ^[1-9][0-9]*$ ]]; then
    echo "❌ --rounds 参数必须为正整数轮数，收到: $ROUNDS_N"; exit 1
  fi
  if [ -n "$KEEP_N" ] && ! [[ "$KEEP_N" =~ ^[1-9][0-9]*$ ]]; then
    echo "❌ --keep 参数必须为正整数份数，收到: $KEEP_N"; exit 1
  fi
  # 采集的意义在于落 JSON 攒趋势；配 --no-save 属自相矛盾，从回放参数中剔除并提示
  if [ "$SAVE_JSON" = "0" ]; then
    echo "  ⚠️  --watch 需要 JSON 落盘供 trends.sh 使用，已忽略 --no-save"
    CA2=()
    for ca in "${CLEAN_ARGS[@]}"; do
      [ "$ca" != "--no-save" ] && CA2+=("$ca")
    done
    CLEAN_ARGS=("${CA2[@]}")
  fi
  # 每轮都弹浏览器只会刷屏，采集模式剔除 --open（报告仍每轮生成）
  if [ "$OPEN_REPORT" = "1" ]; then
    echo "  ⚠️  采集模式不逐轮打开浏览器，已忽略 --open（HTML 报告仍每轮生成）"
    CA3=()
    has_html=0
    for ca in "${CLEAN_ARGS[@]}"; do [ "$ca" = "--html" ] && has_html=1; done
    for ca in "${CLEAN_ARGS[@]}"; do
      [ "$ca" != "--open" ] && CA3+=("$ca")
    done
    # --open 隐含的 --html 只在父进程生效；子轮回放需显式 --html 才每轮出报告（否则提示与行为不符）
    [ "$has_html" = "0" ] && CA3+=("--html")
    CLEAN_ARGS=("${CA3[@]}")
  fi
  # 逐轮打印 JSON 只会刷屏，采集模式剔除 --json（JSON 仍每轮落盘 results/）
  if [ "${GEN_JSON_OUT:-0}" = "1" ]; then
    echo "  ⚠️  采集模式不逐轮打印 JSON，已忽略 --json（JSON 仍每轮落盘 results/）"
    CA4=()
    for ca in "${CLEAN_ARGS[@]}"; do
      [ "$ca" != "--json" ] && CA4+=("$ca")
    done
    CLEAN_ARGS=("${CA4[@]}")
  fi
  # 断点续采：状态文件存 签名+已完成轮数；Ctrl-C 中断后重跑同命令自动续采（跑满 --rounds 任务完成即清除）
  # 签名 = 间隔+轮数上限+DNS列表（任一变化视为新任务，从头开始）
  mkdir -p results
  WSTATE="results/.compare-watch-state"
  WSIG="watch=${WATCH_N}|rounds=${ROUNDS_N}|dns=${DNS_ARGS[*]}"
  WSTART=0
  if [ -f "$WSTATE" ]; then
    _wsig=$(sed -n '1p' "$WSTATE")
    _wdone=$(sed -n '2p' "$WSTATE")
    if [ "$_wsig" = "$WSIG" ] && [[ "$_wdone" =~ ^[0-9]+$ ]]; then
      WSTART=$_wdone
      echo "🔁 断点续采: 上次同参数采集已完成 ${WSTART} 轮，从第 $((WSTART + 1)) 轮继续"
    fi
  fi
  WROUND=$WSTART
  WDONE=$WSTART   # 已完整跑完的轮数（Ctrl-C 打断在子轮中时，该轮不计入"完成"）
  # --keep 的可见范围：只看"本会话开始时就有的" + "本会话自己采出来的" JSON。
  # 不能直接 glob results/compare-*.json —— 采集长跑期间若有人手动跑一次对比，
  # 那份新 JSON 会被当成"最老的一份"清掉（并发写入者没料到自己的数据被删）。
  WOWN=()
  for _wf in results/compare-*.json; do [ -e "$_wf" ] && WOWN+=("$_wf"); done
  trap 'echo ""; echo "🛑 已停止采集（共完成 ${WDONE} 轮${ROUNDS_N:+/共 ${ROUNDS_N} 轮}；重跑同命令将从第 $((WDONE + 1)) 轮继续，可用 bash trends.sh --html 查看趋势）"; exit 0' INT TERM
  # 子轮经环境变量感知采集间隔：HTML 报告加 meta refresh，挂屏页面到点自动刷新
  export COMPARE_REFRESH_SEC=$((WATCH_N * 60))
  echo "⏱️  定时采集: 每 ${WATCH_N} 分钟一轮${ROUNDS_N:+（共 ${ROUNDS_N} 轮）}${KEEP_N:+，保留最近 ${KEEP_N} 份JSON}（Ctrl-C 停止）  对比DNS: ${DNS_ARGS[*]}"
  # 有 --rounds 时给预计完成时间（按剩余轮数×间隔估算，不含单轮测试耗时；断点续采后剩余轮数相应减少）
  if [ -n "$ROUNDS_N" ]; then
    ETA_T=$(date_plus_minutes $(( (ROUNDS_N - WSTART) * WATCH_N )))
    [ -n "$ETA_T" ] && echo "  📅 预计完成 ≈ ${ETA_T}（剩 $((ROUNDS_N - WSTART)) 轮 × ${WATCH_N} 分钟，不含单轮测试耗时）"
  fi
  while :; do
    WROUND=$((WROUND+1))
    echo ""
    echo "════ 第 ${WROUND} 轮采集 $(date '+%Y-%m-%d %H:%M:%S') ════"
    # 子轮重放（含 --html/--md 等原参数）；子轮自身 exit 2（全不可达）不终止采集
    # 必须用 SCRIPT_DIR 拼绝对路径：本脚本开头已 cd 到 SCRIPT_DIR，若此前用 `bash "$0"`，
    # 以「带目录的相对路径」调用（如 `bash dns-test/compare.sh … --watch`）时 $0 是相对路径，
    # cd 之后解析成 <项目>/dns-test/compare.sh → 每轮子进程直接失败而采集进度照常推进。
    SUB_RC=0
    bash "$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")" "${CLEAN_ARGS[@]}" || SUB_RC=$?
    if [ "$SUB_RC" -ne 0 ] && [ "$SUB_RC" -ne 2 ]; then
      # 2=全部不可达，是有效的数据结论；其它非零=子轮真的失败，绝不能当作"本轮完成"
      echo "  ⚠️  本轮子进程异常退出（rc=${SUB_RC}），本轮不计入已完成轮数；请检查上方子轮报错"
      printf '%s\n%s\n' "$WSIG" "$WDONE" > "$WSTATE"
      continue
    fi
    WDONE=$WROUND
    # 每轮落进度（断点续采依据；JSON glob 不含隐藏文件，不会混入 --keep 清理范围）
    printf '%s\n%s\n' "$WSIG" "$WDONE" > "$WSTATE"
    # 记录本轮子进程新写出的 JSON（本会话归属），供 --keep 精确统计
    for _nf in results/compare-*.json; do
      [ -e "$_nf" ] || continue
      _known=0
      for _of in "${WOWN[@]}"; do [ "$_of" = "$_nf" ] && _known=1; done
      [ "$_known" = "0" ] && WOWN+=("$_nf")
    done
    # --keep K：只清"本会话归属"文件里最老的（字典序=时间序，与 trends --prune 同口径）
    if [ -n "$KEEP_N" ]; then
      KFILES=()
      for kf in "${WOWN[@]}"; do [ -e "$kf" ] && KFILES+=("$kf"); done
      KTOT=${#KFILES[@]}
      if [ "$KTOT" -gt "$KEEP_N" ]; then
        KDEL=$((KTOT - KEEP_N))
        ki=0
        for kf in "${KFILES[@]}"; do
          ki=$((ki+1))
          [ "$ki" -le "$KDEL" ] && rm -f "$kf"
        done
        echo "  ♻️  --keep: 已清理 ${KDEL} 份旧JSON（保留最近 ${KEEP_N} 份）"
      fi
    fi
    # 轮数到限：跑满即收工（任务完成，清除断点状态——下次重跑同命令从头开始），不再进入等待
    if [ -n "$ROUNDS_N" ] && [ "$WROUND" -ge "$ROUNDS_N" ]; then
      rm -f "$WSTATE"
      echo ""
      # 用了 --rounds 就必须区分"采满"与"只跑了次数"：子轮失败的轮次不算完成
      if [ "$WDONE" -ge "$ROUNDS_N" ]; then
        echo "✅ 已完成指定 ${ROUNDS_N} 轮采集（可用 bash trends.sh --html 查看趋势）"
        exit 0
      fi
      echo "⚠️  已达 ${ROUNDS_N} 轮上限，但仅 ${WDONE} 轮成功（其余子进程异常退出），未采满 ${ROUNDS_N} 轮"
      exit 1
    fi
    echo "  ⏳ ${WATCH_N} 分钟后进行下一轮（Ctrl-C 停止）"
    # sleep 后台化 + wait：Ctrl-C 能立即中断等待而不是等满整个间隔
    sleep $((WATCH_N * 60)) & wait $!
  done
fi

print_header "多DNS对比测试 (v3) — $( [ "$MODE" = "full" ] && echo "完整版 77~78项/DNS" || echo "lite精简版 ${LITE_ITEMS}项/DNS" )"
echo "  对比DNS: ${DNS_ARGS[*]}"
echo "  测试并发: ${COMPARE_MAX_CONCURRENCY:-3}（设1为串行最稳）"
T0=$(date +%s)

# ---------- 当前系统 DNS 检测（只读展示用：对比表 👤 标记；读取失败静默跳过，不影响测试） ----------
# 优先级：macOS scutil --dns → systemd resolvectl dns → resolv.conf 候选（依序取第一个含 nameserver 的文件）：
#   ① /etc/resolv.conf —— WSL / 普通 Linux
#   ② $PREFIX/etc/resolv.conf —— Android/Termux：/etc 是只读的 /system/etc 且通常没有该文件，
#      BIND 系工具（dig/host/nslookup）读的正是前缀里这一份 —— 也正是本脚本全部测量所用的解析器
# 逐级兜底而非并集：高优先级来源命中就不再读低优先级，免得把 systemd 的 127.0.0.53 stub 之类噪声混进列表。
# CUR_DNS_RESOLV_CONFS 非空时**跳过平台探针**，直接按它（空格分隔的文件清单）取，用于测试/容器/显式固定。
CUR_DNS_LIST=(); CUR_SRC=""
if [ -n "${CUR_DNS_RESOLV_CONFS:-}" ]; then
  CUR_CONF_CANDIDATES="$CUR_DNS_RESOLV_CONFS"
else
  CUR_CONF_CANDIDATES="/etc/resolv.conf ${PREFIX:-}/etc/resolv.conf"
  if [ "$(uname -s)" = "Darwin" ] && command -v scutil >/dev/null 2>&1; then
    for _ns in $(scutil --dns 2>/dev/null | sed -n 's/^ *nameserver\[[0-9][0-9]*\] : \([0-9a-fA-F.:]*\)$/\1/p' | sort -u); do
      CUR_DNS_LIST+=("$_ns")
    done
    [ ${#CUR_DNS_LIST[@]} -gt 0 ] && CUR_SRC="scutil --dns"
  fi
  if [ ${#CUR_DNS_LIST[@]} -eq 0 ] && command -v resolvectl >/dev/null 2>&1 && resolvectl dns >/dev/null 2>&1; then
    for _ns in $(resolvectl dns 2>/dev/null | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}|([0-9a-fA-F]{1,4}:){2,7}[0-9a-fA-F]{0,4}' | sort -u); do
      CUR_DNS_LIST+=("$_ns")
    done
    [ ${#CUR_DNS_LIST[@]} -gt 0 ] && CUR_SRC="resolvectl dns"
  fi
fi
if [ ${#CUR_DNS_LIST[@]} -eq 0 ]; then
  for _src in $CUR_CONF_CANDIDATES; do
    [ -n "$_src" ] || continue
    _got=$(resolv_conf_servers "$_src")
    [ -n "$_got" ] || continue
    for _ns in $_got; do CUR_DNS_LIST+=("$_ns"); done
    CUR_SRC="$_src"
    break
  done
fi
# is_current_dns <addr>：该地址是否为当前系统在用 DNS（线性查，兼容bash 3.2）
is_current_dns() {
  [ ${#CUR_DNS_LIST[@]} -eq 0 ] && return 1
  for _c in "${CUR_DNS_LIST[@]}"; do [ "$_c" = "$1" ] && return 0; done
  return 1
}
if [ ${#CUR_DNS_LIST[@]} -gt 0 ]; then
  echo "  👤 当前系统DNS: ${CUR_DNS_LIST[*]}"
  [ -n "$CUR_SRC" ] && echo "     来源: ${CUR_SRC}"
fi

# dns_preset_label 已下沉 lib/core.sh（compare/trends 共用，报告口径一致）

# ============================================================================
# 1) 延迟探测：每DNS 3次dig（par_run并行），取中位数 + 抖动(max-min)
#    平行数组 DELAY_VAL[i] / JITTER_VAL[i] 对应 DNS_ARGS[i]
# ============================================================================
DELAY_VAL=()
JITTER_VAL=()
echo ""
echo "  ━━━ [0] 延迟探测（每DNS 3次dig → 中位数/抖动） ━━━"
PARR_CMDS=()
for d in "${DNS_ARGS[@]}"; do
  for i in 1 2 3; do
    PARR_CMDS+=("dig @$(dig_target "$d") www.baidu.com A +time=2 +tries=1 2>/dev/null | sed -n 's/.*Query time: \\([0-9]*\\) msec.*/\\1/p'")
  done
done
par_run
idx=0
for d in "${DNS_ARGS[@]}"; do
  vals=()
  for i in 1 2 3; do
    v=$(cat "${PARR_TMPDIR}/${idx}.out" 2>/dev/null | tr -d '[:space:]')
    [ -n "$v" ] && [[ "$v" =~ ^[0-9]+$ ]] && vals+=("$v")
    idx=$((idx+1))
  done
  if [ ${#vals[@]} -gt 0 ]; then
    sorted=$(printf '%s\n' "${vals[@]}" | sort -n)
    DELAY_VAL+=("$(echo "$sorted" | sed -n "$(( (${#vals[@]} / 2) + 1 ))p")")
    # 抖动 = 样本最大-最小（3样本内体现波动；单样本为0）
    vmin=$(echo "$sorted" | head -1); vmax=$(echo "$sorted" | tail -1)
    JITTER_VAL+=("$((vmax - vmin))")
    printf "     ✅ %-42s 延迟中位 %sms 抖动±%sms (样本%d)\n" "$d" "${DELAY_VAL[${#DELAY_VAL[@]}-1]}" "${JITTER_VAL[${#JITTER_VAL[@]}-1]}" "${#vals[@]}"
  else
    DELAY_VAL+=("")
    JITTER_VAL+=("")
    printf "     ❌ %-42s 不可达（3次dig均无响应）\n" "$d"
  fi
done

# ============================================================================
# 2) lite 测试（批次并发，上限 MAXC）
#    平行数组 SCORE_VAL[i] / STAB_VAL[i] 对应 DNS_ARGS[i]
# ============================================================================
SCORE_VAL=()
STAB_VAL=()
ITEMS_TOTAL=()   # 每 DNS 的项数（来自 lite/full --emit-kv 的 total=；写进 JSON 便于跨模式/跨版本对比口径）
MAXC="${COMPARE_MAX_CONCURRENCY:-3}"
[[ "$MAXC" =~ ^[1-9][0-9]*$ ]] || MAXC=3
echo ""
echo "  ━━━ [1] 测试（$( [ "$MODE" = "full" ] && echo "完整版 77~78项" || echo "lite精简版 ${LITE_ITEMS}项" )/DNS, 并发${MAXC}） ━━━"
TMPD=$(mktemp -d "${TMPDIR:-/tmp}/dns-test-compare.XXXXXX") || { echo "❌ 无法创建临时目录（TMPDIR=${TMPDIR:-/tmp} 不可写）"; exit 1; }
TMPDIR_LIST+=("$TMPD")

IDX_MAP=()
for i in "${!DNS_ARGS[@]}"; do
  if [ -z "${DELAY_VAL[$i]}" ]; then
    SCORE_VAL[$i]="不可达"; STAB_VAL[$i]="-"
    echo "     ⏭️  ${DNS_ARGS[$i]} 不可达，跳过测试"
    continue
  fi
  echo "     ⏳ ${DNS_ARGS[$i]} 测试中..."
  IDX_MAP+=("$i")
done

pids=(); n=0
for i in "${IDX_MAP[@]}"; do
  # --emit-kv：让 lite/full 额外输出一行机器可读结果，取分不再依赖中文显示文案
  bash "${MODE}.sh" "${DNS_ARGS[$i]}" 0 --emit-kv > "$TMPD/$n.out" 2>&1 &
  pids+=($!)
  n=$((n+1))
  if [ $((n % MAXC)) -eq 0 ]; then
    for p in "${pids[@]}"; do wait "$p" 2>/dev/null; done
    pids=()
  fi
done
for p in "${pids[@]}"; do wait "$p" 2>/dev/null; done

n=0
for i in "${IDX_MAP[@]}"; do
  out=$(cat "$TMPD/$n.out")
  # 取分走 core.sh 的纯函数：主路径 = --emit-kv 的机器可读契约行，
  # 兜底 = 旧版 lite/full 的显示文案（两条路径都有 tests/04 的样本断言）
  IFS='|' read -r _pv_score _pv_stab _pv_total <<< "$(parse_test_output "$out")"
  SCORE_VAL[$i]="$_pv_score"; STAB_VAL[$i]="$_pv_stab"; ITEMS_TOTAL[$i]="$_pv_total"
  if [ -z "${SCORE_VAL[$i]}" ]; then
    # 解析不到评分：把子进程输出尾部打出来。否则失败信息被封在临时目录里、
    # 退出时又被清理，现场只剩一句"不可达"，排障零线索（审阅#17）
    if [ -z "$out" ]; then
      echo "     ⚠️  ${DNS_ARGS[$i]} 子进程无任何输出（${MODE}.sh 启动失败？）"
    else
      echo "     ⚠️  ${DNS_ARGS[$i]} 未能解析评分，子进程输出尾部:"
      printf '%s\n' "$out" | tail -3 | sed 's/^/         /'
    fi
  fi
  [ -z "${SCORE_VAL[$i]}" ] && SCORE_VAL[$i]="不可达"
  [ -z "${STAB_VAL[$i]}" ] && STAB_VAL[$i]="-"
  # 百分号只在有数值时拼接（防 "不可达%" / "稳定性-%" 的破相显示）
  _sv="${SCORE_VAL[$i]}"; [ "$_sv" != "不可达" ] && _sv="${_sv}%"
  _tv="${STAB_VAL[$i]}";  [ "$_tv" != "-" ] && _tv="${_tv}%"
  printf "     ✅ %-42s 评分%s 稳定性%s\n" "${DNS_ARGS[$i]}" "$_sv" "$_tv"
  n=$((n+1))
done

T1=$(date +%s)
COST=$((T1 - T0))

# ============================================================================
# 3) 文本对比结果 + 推荐
# ============================================================================
# ---------- 逐 DNS 展示事实（文本/HTML/MD 三份报告共享） ----------
# 为什么抽函数：三份报告原先各写一遍「标签拼接 / 评分与稳定性显示 / 延迟+抖动 /
# 当前系统 DNS 判定 / HTML 徽章配色」——口径改动要同时改三处，极易漂移。
# 填充（下标与 DNS_ARGS 对齐）：
#   LBL[]      提供商标签（预设内才有；空=无）
#   SV[]       评分显示（"83%" / "不可达"）
#   TV[]       稳定性显示（"100%" / "-"，MD 侧自行把 "-" 映射成 "—"）
#   DV[]       延迟显示（文本用："95±9" / "—"）
#   DVM[]      延迟显示（HTML/MD 用："95ms±9" / "—"，抖动拼在 ms 之后，与旧输出逐字一致）
#   CUR[]      1=当前系统正在使用
#   UNREACH[]  1=不可达
#   BCLS[]/DCLS[]/TCLS[]  HTML 徽章配色（阈值口径与旧实现逐字一致）
compute_show_facts() {
  local i s tv dl
  LBL=(); SV=(); TV=(); DV=(); DVM=(); CUR=(); UNREACH=(); BCLS=(); DCLS=(); TCLS=()
  for i in "${!DNS_ARGS[@]}"; do
    LBL[$i]=""
    _lbl=$(dns_preset_label "${DNS_ARGS[$i]}") && LBL[$i]="$_lbl"
    CUR[$i]=0; is_current_dns "${DNS_ARGS[$i]}" && CUR[$i]=1
    s="${SCORE_VAL[$i]}"; tv="${STAB_VAL[$i]}"; dl="${DELAY_VAL[$i]:-}"
    # 评分
    if [ "$s" = "不可达" ]; then
      SV[$i]="不可达"; UNREACH[$i]=1; BCLS[$i]="bg-n"
    else
      SV[$i]="${s}%"; UNREACH[$i]=0
      BCLS[$i]="bg-g"; [ "$s" -lt 80 ] && BCLS[$i]="bg-a"; [ "$s" -lt 60 ] && BCLS[$i]="bg-r"
    fi
    # 稳定性
    if [ "$tv" = "-" ]; then
      TV[$i]="-"; TCLS[$i]="bg-n"
    else
      TV[$i]="${tv}%"; TCLS[$i]="bg-g"; [ "$tv" -lt 80 ] && TCLS[$i]="bg-a"; [ "$tv" -lt 50 ] && TCLS[$i]="bg-r"
    fi
    # 延迟（含抖动）
    if [ -z "$dl" ]; then
      DV[$i]="—"; DVM[$i]="—"; DCLS[$i]="bg-n"
    else
      DV[$i]="$dl"; DVM[$i]="${dl}ms"; DCLS[$i]="bg-g"
      if [ -n "${JITTER_VAL[$i]:-}" ]; then
        DV[$i]="${DV[$i]}±${JITTER_VAL[$i]}"
        DVM[$i]="${DVM[$i]}±${JITTER_VAL[$i]}"
      fi
      [ "$dl" -ge 100 ] && DCLS[$i]="bg-a"; [ "$dl" -ge 300 ] && DCLS[$i]="bg-r"
    fi
  done
}
compute_show_facts

echo ""
echo "════ 对比结果（总耗时 ${COST}s） ════"
printf "  %-3s %s %s %s %s\n" "#" "$(pad_disp "DNS" 42)" "$(pad_disp "评分" 9)" "$(pad_disp "延迟ms" 10)" "$(pad_disp "稳定性" 8)"
rank=0
for i in "${!DNS_ARGS[@]}"; do
  rank=$((rank+1))
  # 展示值统一来自 compute_show_facts（标签/评分/延迟+抖动/稳定性）
  dshow="${DNS_ARGS[$i]}"
  [ -n "${LBL[$i]}" ] && dshow="${dshow}·${LBL[$i]}"
printf "  %-3d %s %s %s %s\n" "$rank" "$(pad_disp "$dshow" 42)" "$(pad_disp "${SV[$i]}" 9)" "$(pad_disp "${DV[$i]}" 10)" "$(pad_disp "${TV[$i]}" 8)"
done

BEST=""; BEST_IDX=-1; BEST_SCORE=-1; BEST_DELAY=99999
for i in "${!DNS_ARGS[@]}"; do
  [ "${SCORE_VAL[$i]}" = "不可达" ] && continue
  s="${SCORE_VAL[$i]}"; [ -z "$s" ] && continue
  dl="${DELAY_VAL[$i]:-99999}"
  if [ "$s" -gt "$BEST_SCORE" ] || { [ "$s" -eq "$BEST_SCORE" ] && [ "$dl" -lt "$BEST_DELAY" ]; }; then
    BEST="${DNS_ARGS[$i]}"; BEST_IDX=$i; BEST_SCORE=$s; BEST_DELAY=$dl
  fi
done
if [ "$BEST_IDX" -ge 0 ]; then
  echo ""
  _best_note=""
  is_current_dns "$BEST" && _best_note=" — 👤 当前正在使用，无需切换"
  _best_show="$BEST"; _tlbl=$(dns_preset_label "$BEST") && _best_show="${_best_show}（${_tlbl}）"
  echo "  🏆 综合推荐: $_best_show （评分${BEST_SCORE}% 延迟${BEST_DELAY}ms）${_best_note}"
else
  echo ""
  echo "  💀 全部DNS不可达"
fi
# 实测项数（来自 lite/full --emit-kv 的 total=）：与配置估算值不同就提示一句 ——
# 项数会随 STAB_ROUNDS 变化（稳定性项按轮次计分），逐轮比较评分前要先看分母是否一致
ITEMS_SHOW="${ITEMS_TOTAL[0]:-$LITE_ITEMS}"
if [ -n "${ITEMS_TOTAL[0]:-}" ] && [ "${ITEMS_TOTAL[0]}" != "$LITE_ITEMS" ]; then
  echo "  ℹ️  本轮实测项数 ${ITEMS_TOTAL[0]}（配置估算 ${LITE_ITEMS}）：项数随 STAB_ROUNDS 变化，逐轮比较评分前请注意分母"
fi

# ---------- 排名序列（HTML/MD 报告共享）：评分降序 + 延迟升序，不可达沉底 ----------
# 排序键: 可达(1/0)|评分%03d|延迟%05d|原始下标 —— 平行文本排序，兼容 bash 3.2
RANK_LINES=""
for i in "${!DNS_ARGS[@]}"; do
  s="${SCORE_VAL[$i]}"; dl="${DELAY_VAL[$i]:-0}"
  if [ "$s" = "不可达" ]; then
    RANK_LINES="${RANK_LINES}0|000|99999|$i
"
  else
    RANK_LINES="${RANK_LINES}1|$(printf '%03d' "$s")|$(printf '%05d' "$dl")|$i
"
  fi
done
RANKED_IDX=()
while IFS='|' read -r _rk _sk _dk oi; do
  [ -z "$oi" ] && continue
  RANKED_IDX+=("$oi")
done <<EOF
$(printf '%s' "$RANK_LINES" | sort -t'|' -k1,1r -k2,2r -k3,3n)
EOF

# ---------- 切换建议：按当前系统给出可直接复制的命令（只提示，不代执行） ----------
SWITCH_OS=""; SWITCH_LINES=()
if [ "$BEST_IDX" -ge 0 ]; then
  osn=$(uname -s)
  if [ "$osn" = "Darwin" ]; then
    SWITCH_OS="macOS"
    SWITCH_LINES+=("sudo networksetup -setdnsservers Wi-Fi ${BEST}")
    SWITCH_LINES+=("# 其他网络服务名: networksetup -listallnetworkservices 查看，替换 Wi-Fi")
    SWITCH_LINES+=("# 恢复自动获取: sudo networksetup -setdnsservers Wi-Fi \"Empty\"")
  elif [ -r /proc/version ] && grep -qi microsoft /proc/version; then
    SWITCH_OS="WSL"
    SWITCH_LINES+=("sudo sh -c 'echo nameserver ${BEST} > /etc/resolv.conf'")
    SWITCH_LINES+=("# WSL 自动重生成时: /etc/wsl.conf 加 [network] generateResolvConf=false 后 wsl --shutdown 重启")
  elif [ -n "${PREFIX:-}" ] && [ -d "$PREFIX/etc" ]; then
    # Android/Termux：/etc 是只读的 /system/etc（通常也没有 resolv.conf），sudo 也不存在，
    # 照抄"sudo … > /etc/resolv.conf"必然失败。BIND 系工具（dig/host/nslookup）读的是前缀里这一份。
    SWITCH_OS="Android/Termux"
    SWITCH_LINES+=("echo 'nameserver ${BEST}' > \"\$PREFIX/etc/resolv.conf\"")
    SWITCH_LINES+=("# 系统层 DNS（curl/ping/App 走的 Android netd）在 设置→网络→私人DNS / 各 WiFi 详情里改")
    SWITCH_LINES+=("# 追加备用而不是覆盖: printf 'nameserver %s\\n' '${BEST}' >> \"\$PREFIX/etc/resolv.conf\"")
  elif command -v nmcli >/dev/null 2>&1; then
    SWITCH_OS="Linux (NetworkManager)"
    SWITCH_LINES+=("nmcli con mod \"<连接名>\" ipv4.dns \"${BEST}\" && nmcli con up \"<连接名>\"")
    SWITCH_LINES+=("# 连接名查看: nmcli -g NAME,DEVICE con show --active")
  elif command -v resolvectl >/dev/null 2>&1; then
    SWITCH_OS="Linux (systemd-resolved)"
    SWITCH_LINES+=("sudo resolvectl dns <网卡名> ${BEST}")
    SWITCH_LINES+=("# 网卡名查看: ip link")
  else
    SWITCH_OS="${osn}"
    SWITCH_LINES+=("sudo sh -c 'echo nameserver ${BEST} > /etc/resolv.conf'")
  fi
  echo ""
  echo "  🔧 切换到推荐 DNS（${SWITCH_OS}，复制执行）:"
  for sl in "${SWITCH_LINES[@]}"; do
    echo "      $sl"
  done
fi

# ============================================================================
# 4) 结构化JSON结果（默认保存，供趋势积累）
# ============================================================================
# JSON 字符串编码：优先 python3（macOS/Linux 自带），无则 sed 转义回退（审阅#15，零新增硬依赖）
json_enc() {
  local _out
  if command -v python3 >/dev/null 2>&1; then
    # python3 "存在"不等于"可用"（残缺环境/被 wrapper 拦截）：调用失败必须回退，
    # 否则 esc_d 为空会写出 {"addr": , ...} 这种语法非法的 JSON，且已 mv 成正式文件
    _out=$(python3 -c 'import sys,json; print(json.dumps(sys.argv[1], ensure_ascii=False))' "$1" 2>/dev/null)
    if [ -n "$_out" ]; then printf '%s' "$_out"; return 0; fi
  fi
  printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"
}
TS=$(date '+%Y%m%d-%H%M%S')
if [ "$SAVE_JSON" = "1" ]; then
  mkdir -p results
  JF="results/compare-${TS}.json"
  # 同一秒内两次运行会指向同一文件名，mv -f 会静默覆盖掉上一份真实样本；仅冲突时追加 PID 区分
  [ -e "$JF" ] && JF="results/compare-${TS}-$$.json"
  TMPDIR_LIST+=("$JF.tmp.$$")   # 半成品也登记：半成品名不匹配 compare-*.json，中断后会永久残留
  {
    echo "{"
    echo "  \"tool\": \"dns-test/compare.sh\","
    echo "  \"version\": \"${VERSION}\","
    echo "  \"timestamp\": \"$(date '+%Y-%m-%d %H:%M:%S %z')\","
    echo "  \"mode\": \"${MODE}\","
    echo "  \"cost_s\": ${COST},"
    echo "  \"dns\": ["
    i=0
    for d in "${DNS_ARGS[@]}"; do
      esc_d=$(json_enc "$d")
      [ "${SCORE_VAL[$i]}" = "不可达" ] && reachable=false || reachable=true
      comma=""; [ $i -lt $(( ${#DNS_ARGS[@]} - 1 )) ] && comma=","
      echo "    {\"addr\": ${esc_d}, \"score\": \"${SCORE_VAL[$i]}\", \"stab\": \"${STAB_VAL[$i]}\", \"delay_ms\": ${DELAY_VAL[$i]:-0}, \"jitter_ms\": ${JITTER_VAL[$i]:-0}, \"items_total\": ${ITEMS_TOTAL[$i]:-0}, \"reachable\": ${reachable}}${comma}"
      i=$((i+1))
    done
    echo "  ]"
    echo "}"
    # 先写 .tmp.$$ 再原子 mv：避免 trends 并发扫描时读到半截 JSON；同秒双实例共写不同 tmp 互不干扰
    # tmp 也登记进清理清单：中断时兜底删除半成品（半成品不匹配 compare-*.json，永不回收）
  } > "$JF.tmp.$$" && mv -f "$JF.tmp.$$" "$JF"
  echo ""
  echo "  💾 JSON结果已保存: $JF"
  # --json：机器可读 JSON 独占 stdout（fd 3 是启动时保存的原 stdout），
  # 人类可读输出全部走 stderr —— 否则 `compare.sh --json | jq .` 会在第一行报 parse error
  if [ "${GEN_JSON_OUT:-0}" = "1" ]; then
    echo "  📤 JSON 输出（stdout 仅 JSON，人类可读输出已改道 stderr）:"
    cat "$JF" >&3
  fi
fi

# ============================================================================
# 4.5) 环比上次：读取上一份 compare-*.json（排除本轮刚保存的），逐 DNS 算 Δ
#      平行数组 PREV_S/PREV_D/DELTA_S/DELTA_D 对应 DNS_ARGS（空=上次无该DNS或不可达）
# ============================================================================
PREV_TS=""; ANY_DELTA=0
PREV_S=(); PREV_D=(); DELTA_S=(); DELTA_D=()
if [ "$SAVE_JSON" = "1" ] && [ -n "${JF:-}" ]; then
  # glob 字典序迭代，最后一个（排除本轮）即最近一次采集
  PREV_F=""
  for pf in results/compare-*.json; do
    [ -e "$pf" ] || continue
    [ "$pf" = "$JF" ] && continue
    PREV_F="$pf"
  done
  if [ -n "$PREV_F" ]; then
    PREV_TS=$(sed -n 's/.*"timestamp": *"\([^"]*\)".*/\1/p' "$PREV_F" | head -1)
    for i in "${!DNS_ARGS[@]}"; do
      PREV_S[$i]=""; PREV_D[$i]=""; DELTA_S[$i]=""; DELTA_D[$i]=""
      cur_s="${SCORE_VAL[$i]}"; cur_d="${DELAY_VAL[$i]}"
      [ "$cur_s" = "不可达" ] && continue
      [ -z "$cur_d" ] && continue
      # DNS 地址仅含 hex/点/冒号，可安全内嵌 ERE；按行取该 DNS 上次记录
      pline=$(grep -oE "\"addr\": *\"${DNS_ARGS[$i]}\", *\"score\": *\"[^\"]*\", *\"stab\": *\"[^\"]*\", *\"delay_ms\": *[0-9]+" "$PREV_F" | head -1)
      [ -z "$pline" ] && continue
      p_s=$(printf '%s' "$pline" | sed -n 's/.*"score": *"\([^"]*\)".*/\1/p')
      p_d=$(printf '%s' "$pline" | sed -n 's/.*"delay_ms": *\([0-9]*\).*/\1/p')
      [ -z "$p_s" ] || [ -z "$p_d" ] || [ "$p_s" = "不可达" ] && continue
      PREV_S[$i]="$p_s"; PREV_D[$i]="$p_d"
      DELTA_S[$i]=$((cur_s - p_s)); DELTA_D[$i]=$((cur_d - p_d))
      ANY_DELTA=1
    done
  fi
fi
if [ "$ANY_DELTA" = "1" ]; then
  echo ""
  echo "  📈 环比上次采集（${PREV_TS}）:"
  for i in "${!DNS_ARGS[@]}"; do
    [ -z "${PREV_S[$i]}" ] && continue
    printf "       %-42s 评分 %s→%s (%+d)  延迟 %s→%sms (%+d)\n" \
      "${DNS_ARGS[$i]}" "${PREV_S[$i]}" "${SCORE_VAL[$i]}" "${DELTA_S[$i]}" \
      "${PREV_D[$i]}" "${DELAY_VAL[$i]}" "${DELTA_D[$i]}"
  done
fi

# ============================================================================
# 5) HTML 报告（--html）— 零JS/零外部依赖；CSS 变量双主题（自动跟随系统暗色）
# ============================================================================
if [ "$GEN_HTML" = "1" ]; then
  mkdir -p results
  HF="results/report.html"
  # 与 JSON 同口径的原子写：--watch 下页面带 meta refresh 会自动重载，
  # 直接覆写会瞬时渲染出截断 HTML；中断也可能留半截文件
  HFT="$HF.tmp.$$"; TMPDIR_LIST+=("$HFT")
  {
    echo "<!DOCTYPE html>"
    echo "<html lang='zh'>"
    echo "<head>"
    echo "<meta charset='utf-8'>"
    echo "<meta name='viewport' content='width=device-width,initial-scale=1'>"
    echo "<meta name='color-scheme' content='light dark'>"
    # 采集模式（--watch）下子轮经 COMPARE_REFRESH_SEC 感知间隔：挂屏的报告页到点自动刷新
    if [ -n "${COMPARE_REFRESH_SEC:-}" ] && [[ "$COMPARE_REFRESH_SEC" =~ ^[1-9][0-9]*$ ]]; then
      echo "<meta http-equiv='refresh' content='${COMPARE_REFRESH_SEC}'>"
    fi
    echo "<title>DNS对比报告</title>"
    echo "<style>"
    echo ":root{--bg:#f5f7fa;--card:#fff;--tx:#333;--sub:#888;--th-bg:#fafbfc;--th-tx:#666;--line:#eee;--track:#e5e7eb;--green:#22c55e;--amber:#f59e0b;--red:#ef4444;--gtx:#16a34a;--atx:#d97706;--rtx:#dc2626;--rec-bg:#f0fdf4;--rec-bd:#bbf7d0;--rec-tx:#166534;--best:#f0fdf4;--mono:ui-monospace,SFMono-Regular,Menlo,Consolas,'Courier New',monospace}"
    echo "@media(prefers-color-scheme:dark){:root{--bg:#0f172a;--card:#1e293b;--tx:#e2e8f0;--sub:#94a3b8;--th-bg:#283548;--th-tx:#94a3b8;--line:#334155;--track:#334155;--gtx:#4ade80;--atx:#fbbf24;--rtx:#f87171;--rec-bg:#052e16;--rec-bd:#14532d;--rec-tx:#86efac;--best:#052e16}}"
    echo "body{font-family:-apple-system,'PingFang SC','Microsoft YaHei',sans-serif;margin:0;background:var(--bg);color:var(--tx)}"
    echo ".wrap{max-width:860px;margin:24px auto;padding:0 16px}"
    echo ".card{background:var(--card);border-radius:12px;padding:20px 24px;margin:16px 0;box-shadow:0 2px 8px rgba(0,0,0,.06)}"
    echo "h1{font-size:22px;margin:0 0 4px}h2{font-size:17px;margin:0 0 14px;color:var(--sub)}"
    echo ".meta{color:var(--sub);font-size:13px;margin:6px 0 14px}"
    echo ".tbl-wrap{overflow-x:auto;-webkit-overflow-scrolling:touch}"
    echo "table{width:100%;border-collapse:collapse;font-size:14px}"
    echo "th,td{padding:10px 8px;text-align:left;border-bottom:1px solid var(--line);white-space:nowrap}"
    echo "th{background:var(--th-bg);color:var(--th-tx);font-weight:600}"
    echo "tbody tr:nth-child(even){background:rgba(127,127,127,.04)}"
    echo "td.addr{font-family:var(--mono);font-size:13px}"
    echo ".pname{display:block;font-size:11px;color:var(--sub);font-family:inherit;margin-top:1px}"
    echo "tr.best td{background:var(--best)}"
    echo ".rank{font-family:var(--mono);color:var(--sub)}"
    echo ".bdg{display:inline-block;min-width:44px;text-align:center;padding:2px 10px;border-radius:999px;font-size:12px;font-weight:600;font-family:var(--mono)}"
    echo ".bg-g{background:rgba(34,197,94,.14);color:var(--gtx)}.bg-a{background:rgba(245,158,11,.16);color:var(--atx)}.bg-r{background:rgba(239,68,68,.14);color:var(--rtx)}.bg-n{background:rgba(127,127,127,.12);color:var(--sub)}"
    echo ".row{display:flex;align-items:center;gap:10px;margin:9px 0}"
    echo ".lbl{width:180px;flex:none;font-size:13px;font-family:var(--mono);overflow:hidden;text-overflow:ellipsis;white-space:nowrap}"
    echo ".track{flex:1;min-width:60px;height:14px;background:var(--track);border-radius:7px;overflow:hidden}"
    echo ".fill{height:100%;border-radius:7px;min-width:2px}"
    echo ".f-green{background:var(--green)}.f-amber{background:var(--amber)}.f-red{background:var(--red)}"
    echo ".val{flex:none;width:70px;font-size:13px;font-family:var(--mono)}"
    echo ".rec{background:var(--rec-bg);border:1px solid var(--rec-bd);color:var(--rec-tx);padding:12px 16px;border-radius:10px;font-size:15px}"
    echo "pre.cmd{background:var(--th-bg);border:1px solid var(--line);padding:10px 14px;border-radius:8px;overflow-x:auto;font-family:var(--mono);font-size:13px;line-height:1.7;margin:8px 0 4px}"
    echo ".rec.bad-rec{--rec-bg:#fef2f2;--rec-bd:#fecaca;--rec-tx:#991b1b}"
    echo "@media(prefers-color-scheme:dark){.rec.bad-rec{--rec-bg:#450a0a;--rec-bd:#7f1d1d;--rec-tx:#fca5a5}}"
    echo "@media(max-width:600px){.wrap{padding:0 8px}.card{padding:14px}table{font-size:12px}th,td{padding:8px 6px}.lbl{width:120px}.val{width:56px}}"
    echo "@media print{body{background:#fff}.card{box-shadow:none;border:1px solid #ddd;break-inside:avoid}}"
    echo "</style>"
    echo "</head><body>"
    echo "<div class='wrap'>"
    echo "<div class='card'><h1>🌐 DNS 对比报告</h1>"
    echo "<div class='meta'>$(date '+%Y-%m-%d %H:%M:%S') ｜ $( [ "$MODE" = "full" ] && echo "完整版" || echo "lite精简版" ) ${ITEMS_SHOW:+${ITEMS_SHOW}项}/DNS ｜ dns-test ${VERSION} ｜ 耗时${COST}s</div>"
    if [ "$BEST_IDX" -ge 0 ]; then
      _rec_note=""; is_current_dns "$BEST" && _rec_note=" ｜ 👤 当前正在使用"
      # 推荐卡内插的标签同样可被 DEFAULT_DNS_NAME_CSV 覆盖 → 必须转义（报告要分享/归档）
      _rec_best="$BEST"; _rlbl=$(dns_preset_label "$BEST") && _rec_best="${_rec_best}（$(html_escape "$_rlbl")）"
      echo "<div class='rec'>🏆 综合推荐: <b>$(html_escape "$_rec_best")</b> — 评分${BEST_SCORE}% ｜ 延迟${BEST_DELAY}ms${_rec_note}</div>"
    else
      echo "<div class='rec bad-rec'>💀 全部DNS不可达，请检查网络/加速器状态后重试</div>"
    fi
    echo "</div>"
    # 汇总表：消费共享排名序列 RANKED_IDX（评分降序 + 延迟升序，不可达沉底，见 4.5 前计算）
    echo "<div class='card'><h2>排名（按评分，同分比延迟）$( [ "$ANY_DELTA" = "1" ] && echo " ｜ 环比: ${PREV_TS}" )</h2>"
    if [ "$ANY_DELTA" = "1" ]; then
      echo "<div class='tbl-wrap'><table><thead><tr><th>#</th><th>DNS</th><th>评分</th><th>Δ评分</th><th>延迟(ms)</th><th>Δ延迟</th><th>稳定性</th><th>状态</th></tr></thead><tbody>"
    else
      echo "<div class='tbl-wrap'><table><thead><tr><th>#</th><th>DNS</th><th>评分</th><th>延迟(ms)</th><th>稳定性</th><th>状态</th></tr></thead><tbody>"
    fi
    rank=0
    for oi in "${RANKED_IDX[@]}"; do
      rank=$((rank+1))
      # 展示值统一来自 compute_show_facts（口径改动只需改那一处）
      sv="${SV[$oi]}"; tvs="${TV[$oi]}"; bcls="${BCLS[$oi]}"; tcls="${TCLS[$oi]}"
      if [ "${UNREACH[$oi]}" = "1" ]; then
        dcls="bg-n"; dvs="—"; st="<span class='bdg bg-r'>不可达</span>"
      else
        dcls="${DCLS[$oi]}"; dvs="${DVM[$oi]}"; st="<span class='bdg bg-g'>可达</span>"
      fi
      case "$rank" in
        1) mk="🥇";; 2) mk="🥈";; 3) mk="🥉";; *) mk="$rank";;
      esac
      # 不可达的 DNS 不授奖牌（全部故障时给金牌属视觉误导），降级为纯序号
      [ "${SCORE_VAL[$oi]}" = "不可达" ] && mk="$rank"
      rowcls=""; [ "$oi" = "$BEST_IDX" ] && rowcls=" class='best'"
      # 环比单元格（仅有上次数据时渲染 Δ 列）：评分升=绿/降=红，延迟降=绿/升=红，0=中性
      if [ "$ANY_DELTA" = "1" ]; then
        ds="${DELTA_S[$oi]:-}"; dd="${DELTA_D[$oi]:-}"
        if [ -n "$ds" ]; then
          dsc="bg-n"; [ "$ds" -gt 0 ] && dsc="bg-g"; [ "$ds" -lt 0 ] && dsc="bg-r"
          ds_cell="<td><span class='bdg $dsc'>$(printf '%+d' "$ds")</span></td>"
        else
          ds_cell="<td><span class='bdg bg-n'>—</span></td>"
        fi
        if [ -n "$dd" ]; then
          ddc="bg-n"; [ "$dd" -lt 0 ] && ddc="bg-g"; [ "$dd" -gt 0 ] && ddc="bg-r"
          dd_cell="<td><span class='bdg $ddc'>$(printf '%+d' "$dd")ms</span></td>"
        else
          dd_cell="<td><span class='bdg bg-n'>—</span></td>"
        fi
      else
        ds_cell=""; dd_cell=""
      fi
      # 当前系统 DNS 徽章（命中才渲染，不破坏 addr 列等宽字体排版）
      cur_b=""; [ "${CUR[$oi]}" = "1" ] && cur_b=" <span class='bdg bg-n'>👤当前</span>"
      # 提供商标签（地址下方小字副行）。LBL 可能来自 DEFAULT_DNS_NAME_CSV 等环境变量 →
      # 必须转义后再内插，否则报告会被注入/破版（报告是要分享、归档的产物；审阅 M4）
      pl_b=""; [ -n "${LBL[$oi]}" ] && pl_b="<span class='pname'>$(html_escape "${LBL[$oi]}")</span>"
      echo "<tr${rowcls}><td class='rank'>$mk</td><td class='addr'>${DNS_ARGS[$oi]}${cur_b}${pl_b}</td><td><span class='bdg $bcls'>$sv</span></td>${ds_cell}<td><span class='bdg $dcls' title='中位数±抖动(ms)'>$dvs</span></td>${dd_cell}<td><span class='bdg $tcls'>$tvs</span></td><td>$st</td></tr>"
    done
    echo "</tbody></table></div></div>"
    # 切换命令卡片（终端已打印同款；HTML 内 < > 转义防当标签解析）
    if [ "$BEST_IDX" -ge 0 ]; then
      echo "<div class='card'><h2>如何切换到推荐 DNS（${SWITCH_OS}）</h2>"
      echo "<pre class='cmd'>"
      for sl in "${SWITCH_LINES[@]}"; do
        printf '%s\n' "$sl" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'
      done
      echo "</pre>"
      echo "<div class='meta'>命令仅供参考，请确认网络服务名/连接名后再执行；sudo 需输入密码</div>"
      echo "</div>"
    fi
    # 评分条形图（track/fill 自适应布局，小屏不溢出换行）
    echo "<div class='card'><h2>综合评分</h2>"
    for i in "${!DNS_ARGS[@]}"; do
      s="${SCORE_VAL[$i]}"; [ "$s" = "不可达" ] && s=0
      color="f-green"; [ "$s" -lt 80 ] && color="f-amber"; [ "$s" -lt 60 ] && color="f-red"
      sv="${SCORE_VAL[$i]}"; [ "$sv" != "不可达" ] && sv="${sv}%"
      echo "<div class='row'>"
      echo "<span class='lbl' title='${DNS_ARGS[$i]}'>${DNS_ARGS[$i]}</span>"
      echo "<div class='track'><div class='fill ${color}' style='width:${s}%'></div></div>"
      echo "<span class='val'>$sv</span>"
      echo "</div>"
    done
    echo "</div>"
    # 延迟条形图（越低越好，宽度按最大延迟归一）
    echo "<div class='card'><h2>延迟 (ms) — 越低越好</h2>"
    maxd=1
    for i in "${!DNS_ARGS[@]}"; do
      dl="${DELAY_VAL[$i]:-0}"
      [ "$dl" -gt "$maxd" ] 2>/dev/null && maxd="$dl"
    done
    for i in "${!DNS_ARGS[@]}"; do
      dl="${DELAY_VAL[$i]:-0}"
      w=0; [ "$maxd" -gt 0 ] && w=$(( dl * 100 / maxd ))
      color="f-green"
      [ "$dl" -ge 100 ] && color="f-amber"
      [ "$dl" -ge 300 ] && color="f-red"
      [ "${SCORE_VAL[$i]}" = "不可达" ] && color="f-red"
      echo "<div class='row'>"
      echo "<span class='lbl' title='${DNS_ARGS[$i]}'>${DNS_ARGS[$i]}</span>"
      echo "<div class='track'><div class='fill ${color}' style='width:${w}%'></div></div>"
      echo "<span class='val'>${DELAY_VAL[$i]:-—}ms</span>"
      echo "</div>"
    done
    echo "<div class='meta'>颜色: 绿&lt;100ms ｜ 黄100~300ms ｜ 红≥300ms或不可达</div>"
    echo "</div>"
    # 趋势报告互链（有历史聚合才显示；compare 在 results/ 下，trends 报告在 ../trends/）
    if [ -f "trends/report.html" ]; then
      echo "<div class='card'><h2>📈 趋势洞察</h2><div class='meta'>已有历史趋势报告 — <a href='../trends/report.html'>点击查看</a>（多轮聚合/趋势箭头/P95/周对比）</div></div>"
    else
      echo "<div class='card'><h2>📈 趋势洞察</h2><div class='meta'>积累多轮数据后可看趋势: <code>bash trends.sh --html</code></div></div>"
    fi
    echo "</div>"
    echo "</body></html>"
  } > "$HFT" && mv -f "$HFT" "$HF"
  echo ""
  echo "  📄 HTML报告已生成: $HF"
fi

# ---------- --open：生成后自动用系统浏览器打开报告（open_report_file 已下沉 lib/core.sh） ----------
if [ "${OPEN_REPORT:-0}" = "1" ] && [ "${GEN_HTML:-0}" = "1" ] && [ -n "${HF:-}" ]; then
  open_report_file "$HF"
fi

# ============================================================================
# 6) Markdown 报告（--md）— GitHub/PR/Issue 友好，可直接粘贴存档
# ============================================================================
if [ "$GEN_MD" = "1" ]; then
  mkdir -p results
  MF="results/report.md"
  MFT="$MF.tmp.$$"; TMPDIR_LIST+=("$MFT")   # 原子写，理由同 HTML
  {
    echo "# DNS 对比报告"
    echo ""
    echo "> $(date '+%Y-%m-%d %H:%M:%S') ｜ $( [ "$MODE" = "full" ] && echo "完整版" || echo "lite精简版" ) ${ITEMS_SHOW:+${ITEMS_SHOW}项}/DNS ｜ dns-test ${VERSION} ｜ 耗时${COST}s"
    echo ""
    if [ "$BEST_IDX" -ge 0 ]; then
      _md_note=""; is_current_dns "$BEST" && _md_note=" ｜ 👤 当前正在使用"
      _md_best="$BEST"; _blbl=$(dns_preset_label "$BEST") && _md_best="${_md_best}（${_blbl}）"
      echo "**🏆 综合推荐: \`${_md_best}\`** — 评分${BEST_SCORE}% ｜ 延迟${BEST_DELAY}ms${_md_note}"
    else
      echo "**💀 全部DNS不可达，请检查网络/加速器状态后重试**"
    fi
    echo ""
    if [ "$ANY_DELTA" = "1" ]; then
      echo "排名（按评分，同分比延迟；环比基准: ${PREV_TS}）："
      echo ""
      echo "| # | DNS | 评分 | Δ评分 | 延迟 | Δ延迟 | 稳定性 | 状态 |"
      echo "|---|-----|------|-------|------|-------|--------|------|"
    else
      echo "排名（按评分，同分比延迟）："
      echo ""
      echo "| # | DNS | 评分 | 延迟 | 稳定性 | 状态 |"
      echo "|---|-----|------|------|--------|------|"
    fi
    rank=0
    for oi in "${RANKED_IDX[@]}"; do
      rank=$((rank+1))
      # 展示值统一来自 compute_show_facts；MD 习惯：稳定性缺失显示 "—"，延迟带 ms
      sv="${SV[$oi]}"; tv="${TV[$oi]}"; [ "$tv" = "-" ] && tv="—"
      dshow="${DNS_ARGS[$oi]}"; [ -n "${LBL[$oi]}" ] && dshow="${dshow}（${LBL[$oi]}）"
      if [ "${UNREACH[$oi]}" = "1" ]; then
        mk="$rank"; dvs="—"; st="❌ 不可达"
      else
        case "$rank" in 1) mk="🥇";; 2) mk="🥈";; 3) mk="🥉";; *) mk="$rank";; esac
        dvs="${DVM[$oi]}"; st="✅ 可达"
      fi
      cur_md=""; [ "${CUR[$oi]}" = "1" ] && cur_md=" 👤"
      if [ "$ANY_DELTA" = "1" ]; then
        ds="${DELTA_S[$oi]:-}"; dd="${DELTA_D[$oi]:-}"
        ds="$( [ -n "$ds" ] && printf '%+d' "$ds" || echo —)"
        if [ -n "$dd" ]; then
          dd="$(printf '%+d' "$dd")ms"
        else
          dd="—"
        fi
        echo "| ${mk} | \`${dshow}\`${cur_md} | ${sv} | ${ds} | ${dvs} | ${dd} | ${tv} | ${st} |"
      else
        echo "| ${mk} | \`${dshow}\`${cur_md} | ${sv} | ${dvs} | ${tv} | ${st} |"
      fi
    done
    echo ""
    if [ "$BEST_IDX" -ge 0 ]; then
      echo "## 如何切换到推荐 DNS（${SWITCH_OS}）"
      echo ""
      echo '```bash'
      for sl in "${SWITCH_LINES[@]}"; do
        echo "$sl"
      done
      echo '```'
      echo ""
    fi
    echo "---"
    echo "<sub>由 dns-test ${VERSION} 生成；趋势: \`bash trends.sh --html\`；定时采集: \`bash compare.sh DNS1 DNS2 --watch 30\`</sub>"
  } > "$MFT" && mv -f "$MFT" "$MF"
  echo ""
  echo "  📝 Markdown报告已生成: $MF"
fi

# ---------- 退出码 ----------
echo ""
echo "  💡 想看历史趋势？ → bash trends.sh --html   （数据已自动积累，评分/延迟随时间变化一目了然）"
REACH=0
for i in "${!DNS_ARGS[@]}"; do
  [ "${SCORE_VAL[$i]}" != "不可达" ] && REACH=1
done
[ "$REACH" = "0" ] && exit 2
exit 0
