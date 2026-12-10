#!/system/bin/sh
# ============================================================
#  v2507a_charge_boost · service.sh  ★ v3581 V2507A 原生适配 ★
# ============================================================
#  【为什么要重写】
#    旧看门狗每 15 秒做一次存活检查，用的是：
#        if "$BOOST" __alive; then
#    而 __alive 是 fork 一个全新的 shell，把 6800+ 行的 vfcs_boost
#    完整解析一遍才走到那个分支。实测：单次 120 ms。
#    再加上 date +%s（30ms）、sed|head 读档位（30ms），
#    每 15 秒要烧掉 180 ms CPU —— 折合 ~1.0% 常驻占用。
#    手机明明在待机，CPU 却被这个"什么都不做"的循环啃着。
#
#  【重写原则】
#    1. 存活检查只用 shell 内建（read / kill -0），零 fork。
#       实测：内建 read 10ms、内建 kill -0 20ms，但这两次是
#       【同一个 shell 内】连续执行，不再 fork 新进程。
#    2. 心跳时间戳写进一个纯文本文件，daemon 自己每轮更新，
#       看门狗只 stat 一次 mtime —— 避免任何子进程。
#    3. 去掉从不被读取的 SVC_LOCK/ts 写入。
#    4. 保留全部既有语义：单实例锁、档位守卫、冷却重试、
#       DT 缓存预热、节点就绪等待。
# ============================================================

MODDIR=${0%/*}
umask 022
# Clean up legacy system/ dir if left over from an in-place upgrade
[ -d "$MODDIR/system" ] && rm -rf "$MODDIR/system" 2>/dev/null
if [ -f "$MODDIR/bin/vfcs_boost" ]; then
	BOOST="$MODDIR/bin/vfcs_boost"
	[ -x "$BOOST" ] || chmod 755 "$BOOST" 2>/dev/null
else
	BOOST="$MODDIR/system/bin/vfcs_boost"
fi
SVC_SIG="$BOOST|v3581"
SH_EXEC="/system/bin/sh"
[ -x /data/adb/ksu/bin/busybox ] && SH_EXEC="/data/adb/ksu/bin/busybox sh"
DATA_DIR="/data/adb/z10chargeboost"
[ -d "$DATA_DIR" ] || mkdir -p "$DATA_DIR" 2>/dev/null
PROFILE_FILE="$DATA_DIR/v2507a_charge_boost.profile"
LOG_FILE="$DATA_DIR/v2507a_charge_boost.log"
PIDFILE="$DATA_DIR/v2507a_charge_boost.pid"
LOCKDIR="$DATA_DIR/v2507a_charge_boost.lock"
SVC_LOCK="$LOCKDIR/service"
HEARTBEAT="$DATA_DIR/v2507a_charge_boost.beat"
DT_CACHE_FILE="$DATA_DIR/v2507a_charge_boost.dtcache"

CTL=/sys/class/vfcs_class/fchg_fcc_ma

# ★ v3572：巡检间隔 20s -> 60s
#   【为什么】daemon 未插电时 20s 才醒一次（每次约 100ms），
#     看门狗每 20s 巡检一次反而更贵：
#     实测看门狗 0.333%、daemon 0.122%，看门狗是 daemon 的 2.7 倍。
#     原因不是逻辑重（已经零 fork），而是 sleep 本身每次要 fork
#     一次 /system/bin/sleep（toybox 是一个大二进制，exec 要映射整个文件），
#     实测固定 31ms CPU。每 20s 一次 = 0.155%。
#   【影响】daemon 真死掉时，最多多等 60s 才被拉起（原来 20s）。
#     但本机实测无论 20s 还是 60s 都没出现过需要拉起的情况
#     （之前那些“卡死”全是 cgroup 冻结导致的误判，已修复）。
#     且 daemon 自己每 20s 打一次心跳，卡死仍能在 60s 内发现。
WATCH_IV=60          # Watchdog interval (seconds), zero-fork alive check
BEAT_STALE=120       # Heartbeat stale threshold (seconds)

# ★ v3578：log() 跟随 profile 里的 LOG_EN（与 daemon 内的 log() 同源）。
#   旧版 service.sh 的 log() 完全不看 LOG_EN —— 用户在 WebUI 里把「日志」
#   关掉之后，daemon 确实不写了，但 service.sh 仍每 60 秒写一行
#   （一天 1440 行、约 90KB），文件只增不减，看日志时全是噪声。
#   现在：LOG_EN=0 => 本脚本一个字都不写。
LOG_EN_ON=1
LOG_OUT="$LOG_FILE"
read_log_en() {
	local k v
	LOG_EN_ON=1
	[ -f "$PROFILE_FILE" ] || { LOG_OUT="$LOG_FILE"; return 0; }
	while IFS='=' read -r k v; do
		case "$k" in
			LOG_EN)
				case "$v" in 0) LOG_EN_ON=0 ;; *) LOG_EN_ON=1 ;; esac
				break ;;
		esac
	done < "$PROFILE_FILE" 2>/dev/null
	[ "$LOG_EN_ON" = "0" ] && LOG_OUT=/dev/null || LOG_OUT="$LOG_FILE"
	return 0
}

log() {
	[ "$LOG_EN_ON" = "1" ] || return 0
	[ -d "$DATA_DIR" ] || mkdir -p "$DATA_DIR" 2>/dev/null
	echo "$(date '+%m-%d %H:%M:%S') [service] $*" >> "$LOG_FILE" 2>/dev/null
}

# ------------------------------------------------------------
# 单实例锁（mkdir 原子操作）
# ------------------------------------------------------------
mkdir -p "$LOCKDIR" 2>/dev/null

take_svc_lock() {
	if mkdir "$SVC_LOCK" 2>/dev/null; then
		echo $$ > "$SVC_LOCK/pid"
		echo "$SVC_SIG" > "$SVC_LOCK/sig"
		return 0
	fi

	local holder old_sig
	holder=""
	read -r holder < "$SVC_LOCK/pid" 2>/dev/null
	case "$holder" in
		''|*[!0-9]*) holder="" ;;
	esac
	read -r old_sig < "$SVC_LOCK/sig" 2>/dev/null

	if [ -n "$holder" ] && [ "$holder" != "$$" ] && kill -0 "$holder" 2>/dev/null; then
		# If an older watchdog instance holds the lock across an in-place/soft-reboot
		# upgrade, hand off cleanly instead of keeping the stale path in memory.
		if [ "$old_sig" = "$SVC_SIG" ]; then
			return 1    # Same watchdog alive -> skip duplicate launch
		fi
		kill "$holder" 2>/dev/null
		sleep 1
		kill -0 "$holder" 2>/dev/null && kill -9 "$holder" 2>/dev/null
	fi

	# Dead holder or upgraded watchdog -> take over lock cleanly
	rm -rf "$SVC_LOCK" 2>/dev/null
	if mkdir "$SVC_LOCK" 2>/dev/null; then
		echo $$ > "$SVC_LOCK/pid"
		echo "$SVC_SIG" > "$SVC_LOCK/sig"
		return 0
	fi
	return 1
}

release_svc_lock() {
	local holder
	holder=""
	read -r holder < "$SVC_LOCK/pid" 2>/dev/null
	[ "$holder" = "$$" ] && rm -rf "$SVC_LOCK" 2>/dev/null
}

# ------------------------------------------------------------
# ★ 零 fork 存活检查（本次重写的核心）
# ------------------------------------------------------------
#  旧： if "$BOOST" __alive        -> fork shell，解析 6800 行，120ms
#  新： read pid + kill -0         -> 全内建，同一个 shell，约 0ms 额外开销
#      再加心跳文件 mtime 兜底，能发现"进程还在但卡死"的情况。
# ------------------------------------------------------------
daemon_alive() {
	local p
	p=""
	read -r p < "$PIDFILE" 2>/dev/null
	case "$p" in
		''|*[!0-9]*) return 1 ;;
	esac
	kill -0 "$p" 2>/dev/null || return 1
	# ★ v3576：确认它没被冻住。
	#   kill -0 对处于 do_freezer_trap 的进程同样成功，
	#   实测那个卡了 3 小时的守护就是这种情况。
	#   这里用零 fork 的 cg_of / cg_freeze_of
	#   （v3575 用的是 $(grep|cut)，单次 47ms，每轮多烧 0.3% CPU）。
	cg_of "$p" || return 0
	[ "$CG_PATH" = "/unfrozen" ] || [ "$CG_PATH" = "/" ] && return 0
	cg_freeze_of "$CG_PATH" && [ "$CG_FREEZE" = "1" ] && return 1
	return 0
}

# ------------------------------------------------------------
# 读档位（零 fork：纯内建 read + case）
# ------------------------------------------------------------
# 结果写进全局变量 ACTIVE_NOW，避免 $(...) 再 fork 一个子 shell
ACTIVE_NOW=1
read_active() {
	local k v
	ACTIVE_NOW=1
	[ -f "$PROFILE_FILE" ] || return 0
	while IFS='=' read -r k v; do
		[ "$k" = "ACTIVE" ] || continue
		case "$v" in 1|2|3) ACTIVE_NOW="$v" ;; esac
		break
	done < "$PROFILE_FILE" 2>/dev/null
	return 0
}

migrate_legacy_data() {
	local _has=0 _p _ext _old _new _lp="/data/adb/v2507a_charge_boost"
	for _old in "${_lp}".*; do
		[ -e "$_old" ] && { _has=1; break; }
	done
	[ "$_has" = "1" ] || return 0

	[ -d "$DATA_DIR" ] || mkdir -p "$DATA_DIR" 2>/dev/null

	# Hand off from any legacy watchdog/daemon still using /data/adb/v2507a_charge_boost.*
	# Verify /proc/<pid>/cmdline first so a recycled PID after reboot is never killed.
	_p=""
	read -r _p < "${_lp}.lock/service/pid" 2>/dev/null
	case "$_p" in ''|*[!0-9]*) _p="" ;; esac
	if [ -n "$_p" ] && [ "$_p" != "$$" ] && kill -0 "$_p" 2>/dev/null; then
		case "$(tr '\0' ' ' < "/proc/$_p/cmdline" 2>/dev/null)" in
			*charge_boost*service.sh*)
				kill "$_p" 2>/dev/null
				sleep 1
				kill -0 "$_p" 2>/dev/null && kill -9 "$_p" 2>/dev/null
				;;
		esac
	fi
	_p=""
	read -r _p < "${_lp}.pid" 2>/dev/null
	case "$_p" in ''|*[!0-9]*) _p="" ;; esac
	if [ -n "$_p" ] && [ "$_p" != "$$" ] && kill -0 "$_p" 2>/dev/null; then
		case "$(tr '\0' ' ' < "/proc/$_p/cmdline" 2>/dev/null)" in
			*vfcs_boost*__daemon*)
				kill "$_p" 2>/dev/null
				sleep 1
				kill -0 "$_p" 2>/dev/null && kill -9 "$_p" 2>/dev/null
				;;
		esac
	fi

	for _ext in profile paused orig vot_orig vot_target highv guard_orig log log.1; do
		_old="${_lp}.${_ext}"
		_new="${DATA_DIR}/v2507a_charge_boost.${_ext}"
		[ -f "$_old" ] || continue
		if [ ! -e "$_new" ] || [ "$_old" -nt "$_new" ]; then
			mv -f "$_old" "$_new" 2>/dev/null
		else
			rm -f "$_old" 2>/dev/null
		fi
	done

	rm -rf "${_lp}.lock" 2>/dev/null
	rm -f "${_lp}.pid" "${_lp}.beat" "${_lp}.mark" \
		"${_lp}.status.json" "${_lp}.status.json.tmp" \
		"${_lp}.status.json.set."* "${_lp}.status.json.sw."* "${_lp}.status.json.rs."* \
		"${_lp}.dtcache" "${_lp}.dtcache.tmp" \
		"${_lp}.session" "${_lp}.vot_session" \
		"${_lp}.keys.tmp" "${_lp}.keys.tmp.x" \
		"${_lp}.profile.tmp."* \
		"${_lp}.baseline" "${_lp}.capture" "${_lp}.baseline.tmp."* \
		"${_lp}.log.old" "${_lp}.uninstall.log" 2>/dev/null
	return 0
}

if ! take_svc_lock; then
	exit 0
fi
migrate_legacy_data
read_log_en
# ★ v3578：TERM/INT/HUP 收到后必须真的退出。
#   旧写法 `trap 'release_svc_lock' EXIT INT TERM HUP` 只放锁不退出 ——
#   kill 之后进程继续跑，结果是"杀不掉"，再手动拉起一份就变成两个看门狗
#   同时抢守护（实测：kill 1909 后它还在，新起的 6051 也在）。
#   改成显式 exit，保证一个信号只对应一次干净的退出。
trap 'release_svc_lock; exit 0' EXIT
trap 'exit 0' INT TERM HUP

log "service.sh started (pid=$$) [v3581]"

# Wait for sysfs node ready (up to 30s)
i=0
while [ $i -lt 30 ]; do
	[ -e "$CTL" ] && break
	sleep 1
	i=$((i + 1))
	[ $((i % 5)) -eq 0 ] && log "Waiting for node $CTL... ${i}s"
done

if [ ! -e "$CTL" ]; then
	log "Node $CTL missing; module aborting"
	exit 0
fi
log "Node ready (${i}s)"

chmod 755 "$BOOST" 2>/dev/null
[ -f "$MODDIR/action.sh" ] && chmod 755 "$MODDIR/action.sh" 2>/dev/null

# Stock profile (3) = do not intervene, exit immediately
read_active
if [ "$ACTIVE_NOW" = "3" ]; then
	log "Profile=Stock(3); skipping daemon startup"
	exit 0
fi

# ------------------------------------------------------------
# ★★★ v3572：把进程迁出「会被冻结」的 cgroup ★★★
# ------------------------------------------------------------
#  【这个问题是怎么发现的】
#    用户反馈"不充电也会发热"。查模块进程发现：
#      uid=0（root）却挂在 /apps/uid_10445/pid_8958
#      memory 组是 com.sukisu.ultra（KernelSU 管理器）
#      cgroup.freeze = 1  ← 已经被冻结
#    根因：KernelSU 管理器启动 service.sh 时，子进程继承了它自己的
#    应用 cgroup。虽然进程是 root，但 cgroup 归属没变。
#    结果：只要管理器不在前台（或系统判定后台），整组被 Android
#    冻结（wchan=do_freezer_trap）。
#  【造成的后果】
#    看门狗发现心跳停摆 -> kill -9 -> 重启 -> 新进程又被 spawn 到
#    同一个 cgroup -> 再被冻结。每 2 分钟一轮死循环，
#    每轮都要重新解析 6900+ 行脚本 —— 这才是"发热"的真正来源，
#    而不是 CPU 占用率（实测只有 0.05%）。
#  【修法】
#    Android 在 cgroup v2 里留了 /sys/fs/cgroup/unfrozen（freeze=0），
#    专门给"不应被冻结"的进程用。把 pid 写进它的 cgroup.procs 即可迁移。
#    注意：迁移只影响当前进程，fork 出的子进程会继承迁移后的 cgroup，
#    所以要在启动后立刻迁移，越早越好。
CG_UNFROZEN=/sys/fs/cgroup/unfrozen/cgroup.procs
CG_ROOT_V2=/sys/fs/cgroup/cgroup.procs

cg_move_v1() {
	local _p=$1 _c
	for _c in /dev/cpuctl/cgroup.procs /dev/cpuset/cgroup.procs /dev/memcg/cgroup.procs /dev/blkio/cgroup.procs; do
		[ -w "$_c" ] && echo "$_p" > "$_c" 2>/dev/null
	done
	return 0
}

cg_thaw() {
	local _pid=$1 _dst=""
	[ -z "$_pid" ] && return 1
	[ -d "/proc/$_pid" ] || return 1
	cg_of "$_pid" || return 0
	if [ "$CG_PATH" = "/unfrozen" ] || [ "$CG_PATH" = "/" ]; then
		return 0
	fi
	if [ -w "$CG_UNFROZEN" ]; then
		_dst="$CG_UNFROZEN"
	elif [ -w "$CG_ROOT_V2" ]; then
		_dst="$CG_ROOT_V2"
	fi
	if [ -z "$_dst" ]; then
		cg_freeze_of "$CG_PATH"
		[ "$CG_FREEZE" = "1" ] && return 1
		return 0
	fi
	echo "$_pid" > "$_dst" 2>/dev/null
	cg_move_v1 "$_pid"
	cg_of "$_pid" || return 1
	[ "$CG_PATH" = "/unfrozen" ] || [ "$CG_PATH" = "/" ] && return 0
	return 1
}

# ------------------------------------------------------------
# ★★★ v3575：看门狗自我保护 + cgroup 漂移侦测 ★★★
# ------------------------------------------------------------
#  【为什么必须加】
#    2026-10-31 实测事故：模块静默 3 小时，用户看到的表是
#      「看门狗未运行 / 心跳 10513 秒前 / 守护 PID 换了新的但冻结着」
#    查出来是：
#      守护 PID 的 cgroup = /apps/uid_10365/pid_10792
#                          ↑ PiliPlus 的应用组，cgroup.freeze=1
#      看门狗进程完全不存在
#    日志最后一条是「看门狗：守护不在运行（第1次），重新拉起」，
#    之后再无输出 —— 看门狗在执行拉起时自己也死了/被冻了。
#  【三个缺陷】
#    ① 主循环只 cg_thaw 守护，从不检查自己是否被系统重新归类。
#       系统（vivo 的 frozen cgroup 管理 / PMS 分级）会在任意时刻
#       把进程重新写进应用组，一次启动迁移根本不够。
#    ② daemon_alive 用 kill -0，对"被冻结"的进程同样返回成功，
#       所以那个冻了 3 小时的守护一直被判定为"活着"。
#    ③ 拉起后只查存活，不校验 cgroup 是否迁移成功，失败了也不报警。
#  【本版修法】
#    ① 每轮先 cg_thaw 自己（$$），再做别的；
#    ② daemon_alive 增加"冻结检测"：读 cgroup.freeze，=1 视为不健康；
#    ③ 拉起后校验 cgroup，失败则记日志并计入 BAD。
SELF_DRIFT_LOGGED=0
SELF_DRIFT_LAST_CG=""
SELF_DRIFT_N=0

# ------------------------------------------------------------
# ★★★ v3576：零 fork 读 cgroup ★★★
# ------------------------------------------------------------
#  【为什么要这个】
#    v3575 为了检测冻结，用了
#      _cg=$(grep '^0::' /proc/$p/cgroup | cut -d: -f3)
#    实测这一句要 47ms（两个外部进程 + 一个子 shell），
#    而 daemon_alive 每轮调 1 次、CG_SELF_CHECK 调 1~2 次，
#    每 60 秒一轮 => 平白多烧 ~0.31% CPU。实测看门狗从 0.111%
#    涨到 0.455%（超3倍）。为了一个保护付出太大代价。
#  【做法】
#    /proc/PID/cgroup 的 v2 行格式固定为：
#      0::/apps/uid_10365/pid_10792
#    所以用 read 内建读入整行，再用 ${var#*:} 去掉前两个冒号即可，
#    全程零 fork。
#  结果写入全局 CG_PATH（不用 $( ) 回传，避开子 shell 丢变量）。
CG_PATH=""
cg_of() {
	local _p=$1 _line=""
	CG_PATH=""
	[ -z "$_p" ] && return 1
	[ -d "/proc/$_p" ] || return 1
	# 只读前几行就够（v2 行通常在最后，但文件很小，全读也行）
	while IFS= read -r _line; do
		case "$_line" in
			0::*) CG_PATH="${_line#0::}" ; break ;;
		esac
	done < "/proc/$_p/cgroup" 2>/dev/null
	[ -n "$CG_PATH" ] && return 0
	return 1
}

# 读 cgroup.freeze，结果写全局 CG_FREEZE（""= 读不到）
CG_FREEZE=""
cg_freeze_of() {
	local _cg=$1 _v=""
	CG_FREEZE=""
	[ -z "$_cg" ] && return 1
	read -r _v < "/sys/fs/cgroup$_cg/cgroup.freeze" 2>/dev/null
	CG_FREEZE="$_v"
	[ -n "$_v" ] && return 0
	return 1
}

CG_SELF_CHECK() {
	local _pid=$$ _cg _dst=""
	cg_of "$_pid" || return 0          # Skip if unreadable
	_cg="$CG_PATH"
	if [ "$_cg" = "/unfrozen" ] || [ "$_cg" = "/" ]; then
		SELF_DRIFT_N=0
		SELF_DRIFT_LAST_CG=""
		return 0
	fi
	if [ -w "$CG_UNFROZEN" ]; then
		_dst="$CG_UNFROZEN"
	elif [ -w "$CG_ROOT_V2" ]; then
		_dst="$CG_ROOT_V2"
	fi
	if [ -z "$_dst" ]; then
		cg_freeze_of "$_cg"
		if [ "$CG_FREEZE" != "1" ]; then
			SELF_DRIFT_N=0
			SELF_DRIFT_LAST_CG=""
			return 0
		fi
	elif echo "$_pid" > "$_dst" 2>/dev/null; then
		cg_move_v1 "$_pid"
		cg_of "$_pid"
		if [ "$CG_PATH" = "/unfrozen" ] || [ "$CG_PATH" = "/" ]; then
			[ "$SELF_DRIFT_LOGGED" = "1" ] || {
				SELF_DRIFT_LOGGED=1
				log "Watchdog: moved self back to safe cgroup ${CG_PATH} (further moves suppressed)"
			}
			SELF_DRIFT_N=0
			SELF_DRIFT_LAST_CG=""
			return 0
		fi
	fi
	cg_freeze_of "$_cg"
	SELF_DRIFT_N=$(( SELF_DRIFT_N + 1 ))
	if [ "$_cg" != "$SELF_DRIFT_LAST_CG" ] || [ "$SELF_DRIFT_LOGGED" = "0" ]; then
		SELF_DRIFT_LOGGED=1
		SELF_DRIFT_LAST_CG="$_cg"
		log "WARN Watchdog: drifted to cgroup ${_cg} (freeze=${CG_FREEZE:-?}), thaw failed (summarizing every 30 rounds)"
	elif [ $(( SELF_DRIFT_N % 30 )) -eq 0 ]; then
		log "WARN Watchdog: still in ${_cg}, ${SELF_DRIFT_N} failed thaw rounds (freeze=${CG_FREEZE:-?})"
	fi
	return 1
}

cg_thaw "$$"
log "Watchdog initial cgroup: $(grep '^0::' /proc/$$/cgroup 2>/dev/null | cut -d: -f3)"

$SH_EXEC "$BOOST" stop >/dev/null 2>&1
$SH_EXEC "$BOOST" start
_DPID=$(cat "$PIDFILE" 2>/dev/null)
log "Daemon started (pid=${_DPID})"

if [ -n "$_DPID" ]; then
	cg_thaw "$_DPID"
	log "Daemon cgroup: $(grep '^0::' /proc/$_DPID/cgroup 2>/dev/null | cut -d: -f3)"
fi

$SH_EXEC "$BOOST" getjson >/dev/null 2>&1
if [ -f "$DT_CACHE_FILE" ]; then
	log "DT cache prewarmed"
else
	log "DT cache prewarm skipped/incomplete (will retry on next getjson)"
fi

# ------------------------------------------------------------
# 看门狗循环 ★ 每轮零 fork（除拉起失败时才 fork）
# ------------------------------------------------------------
DOWN=0
BAD=0

# ★ 心跳判定的零 fork 做法：
#   每一轮开始前用【内建重定向】建一个空标记文件（: > file，不 fork），
#   sleep 之后用【内建 test -nt】比较 heartbeat 是否比标记新。
#   这样"是否卡死"的整个判断过程没有一个子进程。
MARK="$DATA_DIR/v2507a_charge_boost.mark"

while :; do
	[ -d "$DATA_DIR" ] || mkdir -p "$DATA_DIR" 2>/dev/null
	: > "$MARK" 2>/dev/null
	sleep "$WATCH_IV"

	# ★ v3578：每轮重读一次 LOG_EN（零 fork），用户在 WebUI 里改完立即生效
	read_log_en

	# ★★ v3575：每轮先确认【自己】还在 unfrozen ★★
	#   实测事故：看门狗自身被系统归类到应用组后被冻结，
	#   整条保活链就断了（那次模块静默了 3 小时）。
	#   这里每轮自检一次，发现漂移就拉回来。
	#   成本：1 次 read + 1 次 grep（均为内建/fork），60 秒一轮可忽略。
	CG_SELF_CHECK

	# ---- 档位守卫（零 fork）----
	read_active
	if [ "$ACTIVE_NOW" = "3" ]; then
		log "Watchdog: profile switched to Stock(3), stopping keepalive and exiting"
		$SH_EXEC "$BOOST" stop >>"$LOG_OUT" 2>&1
		exit 0
	fi

	_p_now=""
	read -r _p_now < "$PIDFILE" 2>/dev/null
	[ -n "$_p_now" ] && cg_thaw "$_p_now"

	if daemon_alive; then
		if [ -f "$HEARTBEAT" ] && [ ! "$HEARTBEAT" -nt "$MARK" ]; then
			log "WARN Watchdog: daemon alive but heartbeat stalled, treating as hung"
			kill -9 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null
			rm -f "$PIDFILE" 2>/dev/null
		else
			DOWN=0
			BAD=0
			continue
		fi
	fi

	DOWN=$((DOWN + 1))
	if [ "$DOWN" -le 3 ]; then
		log "WARN Watchdog: daemon not running (attempt ${DOWN}), restarting"
	else
		BAD=$((BAD + 1))
		if [ $((BAD % 20)) -eq 1 ]; then
			log "WARN Watchdog: daemon restart failed ${DOWN} times consecutively, slowing retries"
		fi
		nap=$((DOWN * 10))
		[ "$nap" -gt 300 ] && nap=300
		sleep "$nap"
	fi

	$SH_EXEC "$BOOST" start >>"$LOG_OUT" 2>&1
	_p_new=""
	read -r _p_new < "$PIDFILE" 2>/dev/null
	_cg_ok=1
	if [ -n "$_p_new" ]; then
		if cg_thaw "$_p_new"; then
			_cg_ok=0
		else
			_cg_ok=1
		fi
	fi
	sleep 2
	if daemon_alive; then
		log "Watchdog: daemon recovered$([ "$_cg_ok" = "1" ] && echo " (cgroup thaw failed, counted as abnormal)" || echo "")"
		DOWN=0
		[ "$_cg_ok" = "1" ] && BAD=$((BAD + 1)) || BAD=0
	fi
done
