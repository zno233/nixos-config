#!/usr/bin/env bash
# ================== nix-relay — 让 nix 在墙内顺利完成 rebuild ==================
#
# 问题
#   go-modules / fetchurl / pip / npm / cargo / huggingface / github release 这类"固定输出
#   派生"(FOD, outputHash 固定) 是在构建阶段才联网下载的; 构建跑在 nix-daemon 里, 你 shell
#   里的 GOPROXY、http_proxy 根本传不进去。于是 proxy.golang.org、github 这类一被墙,
#   rebuild 就卡在那一行报 EOF / timeout。
#
# 思路
#   FOD 的输出路径只由 name + outputHash 决定, 与"从哪下、怎么下"无关。所以: 把派生里的
#   下载地址换成一串镜像候选(镜像在前, 原地址兜底), 必要时再注入 GOPROXY / PIP_INDEX_URL
#   等环境变量, 用 nix derivation add 造一个同 hash 的派生去构建。内容校验通过后正好落在
#   原来那个 /nix/store/<hash>-<name> 上, 原 drv 直接命中 —— nix 配置一行都不用改。
#
# 为什么还是一趟失败了才补
#   FOD 是 nix-daemon 在构建阶段下载的, 客户端的 GOPROXY/镜像配置送不进去, 也没法在
#   构建中途插手。所以只能"第一趟让 nix 尽量构建到底"(keep-going, 一次暴露全部卡住的
#   FOD) → 脚本并行用镜像补齐 → 第二趟只补依赖这些 FOD 的剩余派生。第二趟不重新下载,
#   通常几秒钟; 想要只要包、不要第二次运行, 加 --no-follow。
#
# 用法
#   nix-relay                       # 从 stdin 读失败日志
#   nix-relay FAIL.log [FAIL2.log]  # 从文件读失败日志 (可执行文件会被当成命令)
#   nix-relay ~/x.drv 4p6k....drv   # 直接指定要预取的派生 (可写全路径或只写文件名)
#   nix-relay [--] COMMAND...       # 先跑命令, 再拿它的输出当日志
#
# 例
#   sudo nix-relay --follow nixos-rebuild switch --flake .#linux-laptop
#   sudo nix-relay nh os switch
#   sudo nixos-rebuild switch --flake .#linux-laptop 2>&1 | nix-relay
#   nix-relay -j 4 fail.log          # 多个 FOD 并行预取
#   nix-relay -n fail.log            # 只看会改写哪些地址
#   nix-relay --list-rules           # 看当前生效的镜像规则
#   nix-relay --selftest             # 离线自检 (改完脚本跑一下)
#   nix-relay --doctor               # 探一下哪些前缀代理现在是活的
#   nix-relay --git-config           # 打印让 git / flake input 走镜像的配置片段
#   nix-relay nix flake update   # 等价于 --flake-update (自动识别 nix flake update/lock)         # 用镜像更新 flake.lock 里的 github 输入 (不用代理)
#   nix-relay --plan .#foo --follow  # 先补好闭包里的 FOD, 再构建 (少跑一趟)
#
# 选项
#   -n, --dry-run        只显示会改写哪些地址, 不构建
#   -j, --jobs N         并行预取的派生数 (默认按派生数/核数自动, 最多 4)
#       --follow         补救成功后重跑原命令 (COMMAND 模式默认就是开)
#       --no-follow      补完不重跑, 只把包放进 store
#       --keep-going     失败也继续构建其它派生 (能一次暴露多个被卡住的 FOD, 但非网络
#                        原因失败时会把整个闭包白建一遍; 默认关闭)
#       --rounds N       命令模式下最多跑几轮 (默认 3); 每轮都是"跑命令→补 FOD→重跑"
#       --pty / --no-pty 强制/禁止用伪终端跑命令 (默认: 有终端时自动用, 这样 nh、nix 的
#                        进度界面不会被管道吃掉; 无终端时退回 tee 捕获)
#   -q, --quiet          只输出错误和最终汇总
#   -v, --verbose        构建时把 nix 的下载日志实时打到 stderr
#       --all-fods       连"计划要构建"里的 FOD 一起补 (默认只补报错行里失败的派生)
#       --retry N        网络类失败的重试次数 (默认 2)
#       --timeout N      单个 FOD 构建超时秒数 (默认 900, 0 表示不限制)
#       --plan TARGET...
#                        先用 nix build --dry-run 枚举闭包, 提前把其中缺输出的 FOD 补好;
#                        再加 --follow 就顺便把构建跑完 (TARGET 是 nix build 的 installable)
#       --doctor         并发探测前缀代理, 不可用的拉黑 1 小时 (不再白试)
#       --git-config     打印 ~/.gitconfig 片段, 让 git 拉 github 也走镜像
#       --flake-update   用前缀镜像改写 flake.lock 中 github 输入的 rev/narHash
#                        (nix flake update 是客户端 fetcher, 没有派生可改写)
#       --lock-file PATH 配合 --flake-update, 默认 ./flake.lock
#       --proxy URL      给被包裹命令和 FOD 构建注入 http_proxy/https_proxy/all_proxy
#       --github-proxy URL
#                        只用这个前缀代理处理 github 系链接 (可重复; 覆盖内置列表)
#       --no-prefix-proxy
#                        关掉"任意 https 地址都追加前缀代理兜底"
#       --cache          额外注入国内 substituter (默认关: nix.conf 里通常已有替代源)
#       --list-rules     打印生效的镜像规则后退出
#       --selftest       跑离线自检后退出
#   -h, --help           显示本帮助
#   -V, --version        显示版本
#
# 内置镜像 (自动生效, 按优先级尝试, 原地址永远最后兜底)
#   proxy.golang.org / sum.golang.org        → goproxy.cn
#   files.pythonhosted.org / pypi.org        → mirrors.tuna.tsinghua.edu.cn/pypi/web
#   registry.npmjs.org                       → registry.npmmirror.com
#   nodejs.org/dist                          → cdn.npmmirror.com/binaries/node
#   static.crates.io                         → mirrors.tuna.tsinghua.edu.cn/crates.io
#   hackage.haskell.org                      → mirrors.tuna.tsinghua.edu.cn/hackage
#   repo1.maven.org/maven2                   → maven.aliyun.com/repository/public
#   deb.debian.org/debian                    → mirrors.tuna.tsinghua.edu.cn/debian
#   cran.r-project.org                       → mirrors.tuna.tsinghua.edu.cn/CRAN
#   huggingface.co                           → hf-mirror.com
#   static.rust-lang.org / sh.rustup.rs      → mirrors.ustc.edu.cn/rust-static
#   go.dev/dl, dl.google.com/go              → golang.google.cn/dl
#   repo.anaconda.com                        → mirrors.tuna.tsinghua.edu.cn/anaconda
#   download.docker.com                      → mirrors.tuna.tsinghua.edu.cn/docker-ce
#   github.com / raw.githubusercontent.com / codeload.github.com / gist.githubusercontent.com
#   objects.githubusercontent.com / release-assets.githubusercontent.com / gitlab.com /
#   bitbucket.org                            → 每个 github 前缀代理各一份候选
#   其它任意 https 地址                       → 最后追加所有 github 前缀代理
#
# 自定义规则
#   文件: $RULES_FILE, 默认 ${XDG_CONFIG_HOME:-$HOME/.config}/nix-relay/rules
#         (sudo 时自动改用被提权用户的配置目录)
#   格式: 每行 "原前缀<TAB>镜像前缀" (# 开头为注释), 也接受连续两个空格分隔
#         https://download.example.com/	https://mirror.example.com/download/
#
# 环境变量
#   GO_MIRROR       默认 https://goproxy.cn,direct
#   PYPI_MIRROR     默认 https://pypi.tuna.tsinghua.edu.cn/simple
#   NPM_MIRROR      默认 https://registry.npmmirror.com
#   CRATES_MIRROR   默认 https://mirrors.ustc.edu.cn/crates.io-index
#   GITHUB_MIRRORS  空格分隔的前缀代理, 默认
#                   https://ghfast.top/ https://gh-proxy.com/ https://ghproxy.net/ https://github.moeyy.xyz/
#   NIX_MIRRORS     --cache 时附加的 substituter, 默认 ustc / tuna / sjtu
#   RULES_FILE      自定义规则文件路径
#   DEAD_TTL        --doctor/失败自动拉黑的时长(秒), 默认 3600
#   CACHE_DIR       缓存目录, 默认 ${XDG_CACHE_HOME:-$HOME/.cache}/nix-relay
#   NO_COLOR        设了就关掉彩色输出
# ==== 文档结束 ====
set -u -o pipefail

VERSION="2.0"
SELF_NAME="nix-relay"

# ============================== 默认参数 ==============================
GO_MIRROR="${GO_MIRROR:-https://goproxy.cn,direct}"
PYPI_MIRROR="${PYPI_MIRROR:-https://pypi.tuna.tsinghua.edu.cn/simple}"
NPM_MIRROR="${NPM_MIRROR:-https://registry.npmmirror.com}"
CRATES_MIRROR="${CRATES_MIRROR:-https://mirrors.ustc.edu.cn/crates.io-index}"
GITHUB_MIRRORS="${GITHUB_MIRRORS:-https://ghfast.top/ https://gh-proxy.com/ https://ghproxy.net/ https://github.moeyy.xyz/}"
NIX_MIRRORS="${NIX_MIRRORS:-https://mirrors.ustc.edu.cn/nix-channels/store https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store https://mirror.sjtu.edu.cn/nix-channels/store}"
NIX_KEYS="cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= nix-community.cachix.org-1:LwCDjCJNJQf1A1TLBkhsHXOYaGZ03BjHfYDpZHzBfCc="

DRY_RUN=0
FOLLOW=1     # COMMAND 模式默认补完就重跑 (--no-follow 可关)
KEEP_GOING=0 # 默认失败即停: 非网络原因的失败不该把整个闭包继续建完
USE_PTY=0    # 自动: 有终端且系统有 script(1) 时用伪终端
PTY_FORCED=0 # 用户是否显式给了 --pty/--no-pty
ROUNDS=3     # COMMAND 模式最多跑几轮 (每轮: 跑命令 -> 补 FOD -> 重跑)
QUIET=0
USE_CACHE=0
PREFIX_PROXY=1
VERBOSE=0
ALL_FODS=0 # 1 = 连"计划要构建"的 FOD 也一起补 (默认只补真正失败的那些)
RETRIES=2
TIMEOUT=900 # 单个 FOD 构建超时(秒), 0 = 不限制
JOBS=0      # 0 = 自动 (取派生数与 CPU 核数的较小值, 最多 4)
PROXY=""
MODE="" # list-rules | selftest | run
LOG_SRC=""
declare -a LOG_SRCS=()
declare -a CMD=()
declare -a EXTRA_DRVS=()
declare -a GH_PROXIES=()
declare -a ALL_GH_PROXIES=() # 用户配置的原始列表 (--doctor / --git-config 用)
LOCK_FILE=""
GIT_PROXY=""
declare -a FLAKE_INPUT_FILTER=()                  # --flake-update 用的 flake.lock 路径
declare -a PLAN_TARGETS=()

# sudo 时用被提权用户的配置目录
_cfg_home() {
	local d
	for d in "${XDG_CONFIG_HOME:-}" ${SUDO_USER:+/home/$SUDO_USER/.config} "$HOME/.config"; do
		if [[ -n "$d" && -d "$d" ]]; then echo "$d" && return; fi
	done
	echo "$HOME/.config"
}
RULES_FILE="${RULES_FILE:-$(_cfg_home)/nix-relay/rules}"
CACHE_DIR="${CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/nix-relay}"
DEAD_FILE="$CACHE_DIR/dead"      # "<镜像>\t<过期时间戳>"
PREF_FILE="$CACHE_DIR/preferred" # "<镜像>\t<成功次数>"
DEAD_TTL="${DEAD_TTL:-3600}"

# ============================== 输出 ==============================
if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
	C_DIM=$'\e[2m' C_RED=$'\e[31m' C_GRN=$'\e[32m' C_YEL=$'\e[33m' C_RST=$'\e[0m'
else
	C_DIM="" C_RED="" C_GRN="" C_YEL="" C_RST=""
fi

die() {
	printf '%s错误%s: %s\n' "$C_RED" "$C_RST" "$*" >&2; exit 2
}
warn() { printf '%swarn%s %s\n' "$C_YEL" "$C_RST" "$*" >&2; }
info() { ((QUIET)) || printf '%s==>%s %s\n' "$C_DIM" "$C_RST" "$*"; }
detail() { ((QUIET)) || printf '    %s\n' "$*"; }
uniq_lines() { awk '!seen[$0]++'; }

# ============================== 镜像健康状态 & 命中统计 ==============================
_cache_init() { mkdir -p "$CACHE_DIR" 2>/dev/null || true; }

is_dead() {
	[[ -n "${1:-}" && -r "$DEAD_FILE" ]] || return 1
	awk -F'\t' -v m="$1" -v now="$(date +%s)" '$1 == m && $2 + 0 > now { f = 1 } END { exit !f }' "$DEAD_FILE"
}

mark_dead() {
	local m="$1" ttl="${2:-$DEAD_TTL}" now
	[[ -n "$m" ]] || return 0
	_cache_init || return 0
	now="$(date +%s)"
	{
		[[ -r "$DEAD_FILE" ]] && awk -F'\t' -v m="$m" -v now="$now" '($1 != m) && $2 + 0 > now' "$DEAD_FILE"
		printf '%s\t%s\n' "$m" "$((now + ttl))"
	} >"$DEAD_FILE.tmp" 2>/dev/null && mv "$DEAD_FILE.tmp" "$DEAD_FILE"
	return 0
}

mark_alive() {
	local m="$1"
	[[ -n "$m" && -r "$DEAD_FILE" ]] || return 0
	awk -F'\t' -v m="$m" '$1 != m' "$DEAD_FILE" >"$DEAD_FILE.tmp" 2>/dev/null && mv "$DEAD_FILE.tmp" "$DEAD_FILE"
	return 0
}

_mirror_score() {
	[[ -n "${1:-}" && -r "$PREF_FILE" ]] || {
		echo 0; return 0
	}
	awk -F'\t' -v m="$1" '$1 == m { print $2 + 0; f = 1 } END { if (!f) print 0 }' "$PREF_FILE"
}

mark_win() {
	local m="$1" n
	[[ -n "$m" ]] || return 0
	_cache_init || return 0
	n="$(_mirror_score "$m")"
	{
		[[ -r "$PREF_FILE" ]] && awk -F'\t' -v m="$m" '$1 != m' "$PREF_FILE"
		printf '%s\t%s\n' "$m" "$((n + 1))"
	} >"$PREF_FILE.tmp" 2>/dev/null && mv "$PREF_FILE.tmp" "$PREF_FILE"
	return 0
}

# 按历史成功次数排序 + 剔除刚被判定不可用的镜像
order_mirrors() {
	local m scored=""
	local -a out=()
	for m in "${GH_PROXIES[@]}"; do
		is_dead "$m" && continue
		scored+="$(_mirror_score "$m")"$'\t'"$m"$'\n'
	done
	mapfile -t out < <(printf '%s' "$scored" | sed '/^$/d' | sort -rn | cut -f2)
	((${#out[@]})) || out=("${GH_PROXIES[@]}")
	GH_PROXIES=("${out[@]}")
}

# 并行任务输出加前缀, 行级实时转发
_prefix_lines() {
	local p="$1" line
	while IFS= read -r line; do
		printf '%s%s%s %s\n' "$C_DIM" "$p" "$C_RST" "$line"
	done
}

usage() { sed -n '2,/^# ==== 文档结束 ====$/p' "$0" | sed '1d;$d' | sed 's/^# \{0,1\}//'; }

require() { command -v "$1" >/dev/null || die "需要 $1, 但 PATH 里没有"; }

# 秒数保留两位
elapsed() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%.1fs", a-b}'; }

# ============================== 参数解析 ==============================
parse_args() {
	local opt
	while (($#)); do
		case "$1" in
		-n | --dry-run)
			DRY_RUN=1; shift
			;;
		-f | --follow)
			FOLLOW=1; shift
			;;
		--no-follow)
			FOLLOW=0; shift
			;;
		--keep-going)
			KEEP_GOING=1; shift
			;;
		--no-keep-going)
			KEEP_GOING=0; shift
			;;
		--pty)
			USE_PTY=1
			PTY_FORCED=1; shift
			;;
		--no-pty)
			USE_PTY=0
			PTY_FORCED=1; shift
			;;
		--rounds)
			ROUNDS="${2:-}"
			[[ "$ROUNDS" =~ ^[1-9][0-9]*$ ]] || die "--rounds 需要正整数"
			shift 2 || shift
			;;
		-q | --quiet)
			QUIET=1; shift
			;;
		-v | --verbose)
			VERBOSE=1; shift
			;;
		--all-fods)
			ALL_FODS=1; shift
			;;
		--retry)
			RETRIES="${2:-}"
			[[ "$RETRIES" =~ ^[0-9]+$ ]] || die "--retry 需要非负整数"
			shift 2 || shift
			;;
		--timeout)
			TIMEOUT="${2:-}"
			[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "--timeout 需要非负整数 (秒)"
			shift 2 || shift
			;;
		-j | --jobs)
			JOBS="${2:-}"
			[[ "$JOBS" =~ ^[0-9]+$ ]] && ((JOBS > 0)) || die "-j 需要正整数"
			shift 2 || shift
			;;
		--cache)
			USE_CACHE=1; shift
			;;
		--no-prefix-proxy)
			PREFIX_PROXY=0; shift
			;;
		--list-rules)
			MODE="list-rules"; shift
			;;
		--doctor)
			MODE="doctor"; shift
			;;
		--git-config)
			MODE="git-config"; shift
			;;
		--plan)
			MODE="plan"; shift
			;;
		--flake-update)
			MODE="flake-update"; shift
			;;
		--lock-file)
			LOCK_FILE="${2:-}"
			shift 2 || shift
			;;
		--selftest)
			MODE="selftest"; shift
			;;
		-V | --version)
			echo "$SELF_NAME $VERSION"; exit 0
			;;
		-h | --help)
			usage; exit 0
			;;
		-l | --log)
			LOG_SRC="${2:-}"
			shift 2 || shift
			;;
		--proxy)
			PROXY="${2:-}"
			shift 2 || shift
			;;
		--github-proxy)
			opt="${2:-}"
			[[ -n "$opt" && "$opt" != */ ]] && opt="$opt/"
			[[ -n "$opt" ]] || die "--github-proxy 需要一个 URL"
			GH_PROXIES+=("$opt")
			shift 2 || shift
			;;
		--git-proxy)
			opt="${2:-}"
			[[ -n "$opt" && "$opt" != */ ]] && opt="$opt/"
			[[ -n "$opt" ]] || die "--git-proxy 需要一个 URL"
			GIT_PROXY="$opt"
			shift 2 || shift
			;;
		--)
			shift
			CMD=("$@"); break
			;;
		-*) die "未知选项: $1 (用 -h 查看帮助)" ;;
		*)
			if [[ "$MODE" == "plan" ]]; then
				PLAN_TARGETS+=("$1")
				shift
				continue
			fi
			opt="$(expand_drv "$1")"
			if [[ -n "$opt" ]]; then
				EXTRA_DRVS+=("$opt")
				shift
			elif [[ "$1" == "-" ]]; then
				shift
			elif [[ -f "$1" && ! -x "$1" ]]; then
				LOG_SRCS+=("$1")
				shift
			else
				CMD=("$@")
				break
			fi
			;;
		esac
	done
	[[ -n "$LOG_SRC" ]] && LOG_SRCS=("$LOG_SRC" "${LOG_SRCS[@]+"${LOG_SRCS[@]}"}")
	((${#GH_PROXIES[@]})) || read -r -a GH_PROXIES <<<"$GITHUB_MIRRORS"
	ALL_GH_PROXIES=("${GH_PROXIES[@]}")
	order_mirrors
}

# 允许只写 <hash>-<name>.drv 或裸名字, 补成 /nix/store/ 下的真实路径
expand_drv() {
	local p="$1" cand
	[[ "$p" == *.drv ]] || return 0
	if [[ -e "$p" ]]; then echo "$p" && return 0; fi
	cand="/nix/store/$p"
	[[ -e "$cand" ]] && echo "$cand" && return 0
	for cand in /nix/store/*-"$p"; do [[ -e "$cand" ]] && echo "$cand" && return 0; done
	return 0
}

# ============================== 镜像规则表 ==============================
# 一条规则是 "<原文前缀>\t<镜像前缀>"; 命中后把前缀整体替换。
# 顺序即优先级: 用户规则 > 专用镜像 > github 前缀代理。
declare -a RULES=()
declare -A URL_CACHE=()   # 同一个 URL 只算一次候选
declare -a MIRROR_URLS=() # 最近一次改写的候选地址 (省掉再查一遍 jq)
declare -a MIRROR_ENVS=() # 最近一次注入的环境变量 K=V
MIRROR_KEY=""
add_rule() { RULES+=("$1"$'\t'"$2"); }

load_user_rules() {
	local from to
	[[ -r "$RULES_FILE" ]] || return 0
	while IFS= read -r line || [[ -n "$line" ]]; do
		line="${line%$'\r'}"
		line="${line#"${line%%[![:space:]]*}"}"
		line="${line%"${line##*[![:space:]]}"}"
		[[ -z "$line" || "$line" == \#* ]] && continue
		if [[ "$line" == *$'\t'* ]]; then
			from="${line%%$'\t'*}"
			to="${line#*$'\t'}"
		elif [[ "$line" == *[[:space:]][[:space:]]* ]]; then
			from="${line%%[[:space:]][[:space:]]*}"
			to="${line#*"$from"}"
		else
			continue
		fi
		line="${to#"${to%%[![:space:]]*}"}"
		to="${line%"${line##*[![:space:]]}"}"
		from="${from%"${from##*[![:space:]]}"}"
		[[ -n "$from" && -n "$to" ]] && add_rule "$from" "$to"
	done <"$RULES_FILE"
}

build_rules() {
	local h m
	RULES=()
	load_user_rules
	add_rule "https://proxy.golang.org/" "https://goproxy.cn/"
	add_rule "https://sum.golang.org/" "https://goproxy.cn/sumdb/sum.golang.org/"
	add_rule "https://files.pythonhosted.org/" "https://mirrors.tuna.tsinghua.edu.cn/pypi/web/"
	add_rule "https://pypi.org/" "https://mirrors.tuna.tsinghua.edu.cn/pypi/web/"
	add_rule "https://registry.npmjs.org/" "https://registry.npmmirror.com/"
	add_rule "https://nodejs.org/dist/" "https://cdn.npmmirror.com/binaries/node/"
	add_rule "https://static.crates.io/" "https://mirrors.tuna.tsinghua.edu.cn/crates.io/"
	add_rule "https://hackage.haskell.org/" "https://mirrors.tuna.tsinghua.edu.cn/hackage/"
	add_rule "https://repo1.maven.org/maven2/" "https://maven.aliyun.com/repository/public/"
	add_rule "https://deb.debian.org/debian/" "https://mirrors.tuna.tsinghua.edu.cn/debian/"
	add_rule "https://cran.r-project.org/" "https://mirrors.tuna.tsinghua.edu.cn/CRAN/"
	add_rule "https://huggingface.co/" "https://hf-mirror.com/"
	add_rule "https://static.rust-lang.org/" "https://mirrors.ustc.edu.cn/rust-static/"
	add_rule "https://sh.rustup.rs" "https://mirrors.ustc.edu.cn/rust-static/rustup"
	add_rule "https://go.dev/dl/" "https://golang.google.cn/dl/"
	add_rule "https://dl.google.com/go/" "https://golang.google.cn/dl/"
	add_rule "https://repo.anaconda.com/" "https://mirrors.tuna.tsinghua.edu.cn/anaconda/"
	add_rule "https://download.docker.com/" "https://mirrors.tuna.tsinghua.edu.cn/docker-ce/"
	# 前缀代理: 替换后正好是 "<镜像>https://github.com/..."
	for h in github.com raw.githubusercontent.com codeload.github.com \
		gist.githubusercontent.com objects.githubusercontent.com \
		release-assets.githubusercontent.com gitlab.com bitbucket.org; do
		for m in "${GH_PROXIES[@]}"; do add_rule "https://$h/" "${m}https://$h/"; done
	done
}

print_rules() {
	local from to
	if [[ -r "$RULES_FILE" ]]; then
		info "自定义规则: $RULES_FILE"
	else info "自定义规则: (无; 可创建 $RULES_FILE)"; fi
	printf '%s\n' "${RULES[@]}" | while IFS=$'\t' read -r from to; do
		if [[ "$to" == *"$from" ]]; then
			printf '  %-40s -> %s (前缀代理)\n' "$from" "${to%"$from"}"
		else
			printf '  %-40s -> %s\n' "$from" "$to"
		fi
	done
	((PREFIX_PROXY)) && printf '  %-40s -> %s\n' "(兜底) 任意 https 地址" "${GH_PROXIES[*]}"
	return 0
}

# 一个 URL → 候选列表 (镜像在前, 原地址其后, 通用前缀代理最后)
url_candidates() {
	local u="$1" r from to cand res
	local -a out=()

	if [[ -n "${URL_CACHE[$u]:-}" ]]; then
		printf '%s\n' "${URL_CACHE[$u]}"
		return 0
	fi

	case "$u" in
	mirror://pypi/*)
		out+=("https://mirrors.tuna.tsinghua.edu.cn/pypi/web/packages/source/${u#mirror://pypi/}")
		out+=("https://files.pythonhosted.org/packages/source/${u#mirror://pypi/}")
		;;
	mirror://gnu/*)
		out+=("https://mirrors.tuna.tsinghua.edu.cn/gnu/${u#mirror://gnu/}")
		;;
	esac

	for r in "${RULES[@]}"; do
		from="${r%%$'\t'*}"
		to="${r#*$'\t'}"
		[[ "$u" == "$from"* ]] && out+=("$to${u#"$from"}")
	done

	out+=("$u")

	if ((PREFIX_PROXY)) && [[ "$u" == https://* ]]; then
		for cand in "${GH_PROXIES[@]}"; do out+=("$cand$u"); done
	fi

	res="$(printf '%s\n' "${out[@]}" | uniq_lines)"
	URL_CACHE[$u]="$res"
	printf '%s\n' "$res"
}

# ============================== NIX_CONFIG 注入 ==============================
nix_config_extra() {
	local out subs keys
	out="fallback = true"$'\n'"connect-timeout = 10"
	((KEEP_GOING)) && out+=$'\n'"keep-going = true"
	if ((USE_CACHE)); then
		subs="$(nix config show substituters 2>/dev/null | tr '\n' ' ')"
		keys="$(nix config show trusted-public-keys 2>/dev/null | tr '\n' ' ')"
		# shellcheck disable=SC2086
		out+=$'\n'"substituters = $(printf '%s\n' $NIX_MIRRORS $subs | awk '/^https?:\/\// && !seen[$0]++' | tr '\n' ' ')"
		# shellcheck disable=SC2086
		out+=$'\n'"trusted-public-keys = $(printf '%s\n' $NIX_KEYS $keys | awk '/^[A-Za-z0-9._-]+:/ && !seen[$0]++' | tr '\n' ' ')"
	fi
	printf '%s\n' "$out"
}

apply_nix_config() {
	local extra
	extra="$(nix_config_extra)"
	[[ -n "${NIX_CONFIG:-}" ]] && extra+=$'\n'"$NIX_CONFIG"
	export NIX_CONFIG="$extra"
}

# ============================== 派生分析 ==============================
drv_json() { nix derivation show "$1" 2>/dev/null | jq -c '.derivations | to_entries[0].value'; }

is_fod() {
	jq -e '((.outputs // {}) | to_entries | any(.value.hash != null))
         or (((.structuredAttrs // .env) // {}) | has("outputHash"))' >/dev/null 2>&1
}

json_key() { jq -r 'if has("structuredAttrs") then "structuredAttrs" else "env" end' <<<"$1"; }

json_urls() {
	jq -r '((.structuredAttrs // .env) // {}) as $s
         | [ ($s.url? // empty),
             (($s.urls? // empty)
              | if type == "array" then .[]
                elif type == "string" then (split(" ")[])
                else empty end) ] | .[]' <<<"$1"
}

# 根据派生内容挑出该注入的镜像环境变量, 输出 "K=V" 行
mirror_env() {
	local blob="$1"
	if [[ "$blob" =~ go\ mod\ (vendor|download)|GOPROXY|GOFLAGS ]]; then
		printf 'GOPROXY=%s\n' "$GO_MIRROR"
	fi
	if [[ "$blob" =~ pip\ download|pipDownloadHook|pypi\.org|PIP_INDEX ]]; then
		printf 'PIP_INDEX_URL=%s\n' "$PYPI_MIRROR"
		printf 'PIP_TRUSTED_HOST=%s\n' "pypi.tuna.tsinghua.edu.cn"
	fi
	if [[ "$blob" =~ npm\ (ci|install|pack)|npm_config|npmlock2nix|registry\.npmjs ]]; then
		printf 'NPM_CONFIG_REGISTRY=%s\n' "$NPM_MIRROR"
	fi
	if [[ "$blob" =~ cargo\ (vendor|fetch)|crates\.io|CARGO_HOME ]]; then
		printf 'CARGO_REGISTRIES_CRATES_IO_INDEX=%s\n' "$CRATES_MIRROR"
		printf 'CARGO_REGISTRIES_CRATES_IO_PROTOCOL=%s\n' "sparse"
	fi
	if [[ -n "$PROXY" ]]; then
		printf 'http_proxy=%s\n' "$PROXY"
		printf 'https_proxy=%s\n' "$PROXY"
		printf 'all_proxy=%s\n' "$PROXY"
	fi
	return 0
}

# 把镜像环境变量 + 镜像 URL 塞进派生 JSON, 输出新 JSON
mirror_json() {
	local json="$1" blob key u c vars='{}' kvs
	MIRROR_KEY="" MIRROR_URLS=() MIRROR_ENVS=()
	local -a kv=() cands=()

	blob="$(jq -r '[.. | strings] | join("\n")' <<<"$json")"
	kvs="$(mirror_env "$blob")"
	((${#kvs})) && kv=(${kvs})

	if ((${#kv[@]})); then
		vars="$(printf '%s\n' "${kv[@]}" |
			jq -R -s 'split("\n") | map(select(length > 0) | index("=") as $i | {(.[0:$i]): .[$i+1:]}) | add // {}')"
	fi

	key="$(json_key "$json")"

	while IFS= read -r u; do
		[[ -n "$u" ]] || continue
		while IFS= read -r c; do
			[[ -n "$c" ]] && cands+=("$c")
		done < <(url_candidates "$u")
	done < <(json_urls "$json")

	local -a uniq=()
	mapfile -t uniq < <(printf '%s\n' ${cands[@]+"${cands[@]}"} | sed '/^$/d' | uniq_lines)

	local fin
	fin="$(jq -c --argjson vars "$vars" --arg k "$key" --argjson urls "$(
		printf '%s\n' ${uniq[@]+"${uniq[@]}"} | jq -R . | jq -sc .
	)" '
    reduce ($vars | to_entries[]) as $e (.; .[$k][$e.key] = $e.value)
    | if ($urls | length) > 0 then .[$k].urls = $urls | .[$k].url = $urls[0] else . end
    | if has("structuredAttrs") and (.structuredAttrs | has("env")) then
        .structuredAttrs.env += $vars
      else . end
  ' <<<"$json")"

	MIRROR_KEY="$key"
	MIRROR_URLS=("${uniq[@]}")
	MIRROR_ENVS=()
	((${#kv[@]})) && MIRROR_ENVS=("${kv[@]}")
	printf '%s\n' "$fin"
}

# 从构建日志里找出实际成功的下载地址 (fetchurl 会打 "trying <url>")
chosen_url() {
	local log="$1"
	[[ -r "$log" ]] || return 0
	grep -oE 'trying https?://[^[:space:]]+' "$log" 2>/dev/null | tail -n1 | sed 's/^trying //'
}

declare -A DRV_JSON_FILE=() # drv 路径 -> 预取好的 JSON 文件
declare -A SEEN_DRV=()      # 已经处理过的派生, 多轮之间不重复处理
declare -a TODO=()          # 本轮真正要处理的派生 (已剔除无关/被阻塞的)
declare -a BLOCKED_NAMES=()
SKIP_NONFOD=0  # 被上游 FOD 拖累的非 FOD 派生
SKIP_BLOCKED=0 # 输入还没就绪, 等下一轮

# 一次性把所有派生 JSON 拉下来 (省掉 N 次 nix 启动开销)
prepare_drv_jsons() {
	local dump="$TMPDIR_RUN/derivations.json" i
	((${#DRVS[@]})) || return 0
	nix derivation show "${DRVS[@]}" >"$dump" 2>/dev/null || {
		rm -f "$dump"; return 0
	}
	for i in "${!DRVS[@]}"; do
		# 注意: nix derivation show 的 key 是不带 /nix/store/ 前缀的 <hash>-<name>.drv
		jq -c --arg d "${DRVS[i]}" --arg b "${DRVS[i]##*/}" \
			'.derivations[$d] // .derivations[$b] // empty' "$dump" >"$TMPDIR_RUN/deriv.$i.json" 2>/dev/null
		[[ -s "$TMPDIR_RUN/deriv.$i.json" ]] && DRV_JSON_FILE["${DRVS[i]}"]="$TMPDIR_RUN/deriv.$i.json"
	done
	return 0
}

# 取一个派生已经批量拉好的 JSON (拿不到就现场查)
json_of_drv() {
	local jf="${DRV_JSON_FILE[$1]:-}"
	if [[ -n "$jf" && -s "$jf" ]]; then cat "$jf"; else drv_json "$1"; fi
}

# 派生的输入派生是否都还在 store 里 (树结构: 上游缺了, 下游再补也必然失败)
inputs_present() {
	local json="$1" d
	while IFS= read -r d; do
		[[ -n "$d" ]] || continue
		[[ -e "$d" ]] || return 1
	done < <(jq -r '(.inputs.drvs // {}) | keys[]
                  | if startswith("/nix/store/") then . else "/nix/store/" + . end' <<<"$json" 2>/dev/null)
	return 0
}

# 依赖闭包是否全在本地: 是的话构建时就没必要询问替代源 (每个源超时一次很慢)
deps_present() {
	local p
	while IFS= read -r p; do
		[[ -e "$p" ]] || return 1
	done < <(nix-store -qR "$1" 2>/dev/null)
	return 0
}

# ============================== 预取 ==============================
# 返回: 0 成功/已存在, 1 失败, 2 非 FOD
prefetch_drv() {
	local drv="$1" json out name new newdrv t0 rc=1 got jf c
	local blog="$TMPDIR_RUN/build.$$.$RANDOM.log"

	jf="${DRV_JSON_FILE[$drv]:-}"
	if [[ -n "$jf" && -s "$jf" ]]; then json="$(cat "$jf")"; else json="$(drv_json "$drv")"; fi
	if [[ -z "$json" ]]; then
		warn "读不到派生: ${drv##*/} (可能已被 GC)"
		return 1
	fi

	is_fod <<<"$json" || return 2

	name="${drv##*/}"
	name="${name#*-}"
	name="${name%.drv}"
	[[ -n "$name" ]] || name="?"
	out="$(nix-store -q --outputs "$drv" 2>/dev/null | head -n1)"

	if [[ -n "$out" && -e "$out" ]]; then
		detail "${C_GRN}✓${C_RST} 已在 store 里: $name"
		((DRY_RUN)) && return 3
		return 3
	fi

	# 注意: 不能用 $(...) 调 mirror_json —— 命令替换是子 shell, 里面设的
	# MIRROR_KEY / MIRROR_URLS / MIRROR_ENVS 全都会丢。
	if ! mirror_json "$json" >"$TMPDIR_RUN/new.json"; then
		warn "改写派生失败: $name"
		return 1
	fi
	new="$(cat "$TMPDIR_RUN/new.json")"
	if [[ "$new" == "$json" ]]; then
		detail "${C_YEL}?${C_RST} 没命中任何镜像规则: $name"
		return 1
	fi

	local k="$MIRROR_KEY"
	local -a urls=("${MIRROR_URLS[@]}")

	if ((DRY_RUN)); then
		detail "${C_DIM}会改写为 ${#urls[@]} 个候选地址${C_RST}"
		local i=0
		for u in "${urls[@]}"; do
			i=$((i + 1))
			((i > 3)) && {
				detail "${C_DIM}... 共 ${#urls[@]} 个候选${C_RST}"; break
			}
			detail "  $i) $u"
		done
		return 0
	fi

	((${#MIRROR_ENVS[@]})) && detail "注入: ${MIRROR_ENVS[*]}"

	t0="$(date +%s.%N)"
	if ! newdrv="$(nix derivation add <<<"$new" 2>"$blog.add")" || [[ -z "$newdrv" ]]; then
		warn "nix derivation add 失败: $name"
		sed 's/^/    /' "$blog.add" >&2
		return 1
	fi

	local -a builder_opts=(--fallback)
	deps_present "$newdrv" && builder_opts+=(--option substituters "" --option builders-use-substitutes false)

	local -a runner=()
	if ((TIMEOUT > 0)) && command -v timeout >/dev/null; then runner=(timeout "$TIMEOUT"); fi

	local attempt=1
	while :; do
		if ((VERBOSE)); then
			"${runner[@]}" nix-store --realise "${builder_opts[@]}" "$newdrv" 2>&1 |
				tee "$blog" | sed 's/^/    /' >&2
			rc="${PIPESTATUS[0]}"
		else
			"${runner[@]}" nix-store --realise "${builder_opts[@]}" "$newdrv" >"$blog" 2>&1
			rc=$?
		fi
		((rc == 0)) && break
		# 只对网络类失败重试, 哈希不符之类的重试没意义
		if ((attempt <= RETRIES)) && grep -qiE 'curl|timed out|timeout|resolve|tls|connection reset|network' "$blog"; then
			detail "${C_YEL}第 $attempt 次失败 (网络), 重试 ...${C_RST}"
			attempt=$((attempt + 1))
			sleep 1
			continue
		fi
		break
	done

	if ((rc == 0)); then
		if [[ -n "$out" && ! -e "$out" ]]; then
			warn "构建成功但目标路径不存在: $out"
			return 1
		fi
		got="$(chosen_url "$blog")"
		if [[ -n "$got" ]]; then
			for c in "${GH_PROXIES[@]}"; do
				[[ "$got" == "$c"* ]] && {
					mark_win "$c"; break
				}
			done
		fi
		detail "${C_GRN}✓${C_RST} 已就绪: ${out:-$name} ${C_DIM}($(elapsed "$(date +%s.%N)" "$t0")${got:+, 走 $got})${C_RST}"
		rc=0
	else
		warn "仍然失败: $name"
		tail -n 15 "$blog" | sed 's/^/    /' >&2
		local got_h spec_h
		got_h="$(grep -oE 'got:[[:space:]]+sha256-[A-Za-z0-9+/=]+' "$blog" | head -n1 | awk '{print $2}')"
		spec_h="$(grep -oE 'specified:[[:space:]]+sha256-[A-Za-z0-9+/=]+' "$blog" | head -n1 | awk '{print $2}')"
		if [[ -n "$got_h" ]]; then
			detail "镜像给的内容 hash: $got_h"
			[[ -n "$spec_h" ]] && detail "派生期望的 hash:   $spec_h"
			detail "→ 内容对不上: 镜像可能给了别的版本/被打断, 或这个派生里的 hash 本身已过期"
		fi
		rc=1
	fi
	rm -f "$blog" "$blog.add"
	return "$rc"
}

# ============================== 并行调度 ==============================
supports_wait_p() { ((${BASH_VERSINFO[0]} > 5 || (${BASH_VERSINFO[0]} == 5 && ${BASH_VERSINFO[1]} >= 1))); }

# 从日志里的派生集合筛出"本轮真正该动"的那几个:
#   - 非 FOD: 它们只是被上游 FOD 拖累的依赖/顶层目标 (报错里会成片出现), 直接忽略
#   - 输入还没就绪: 等上游补好后下一轮再说, 这一轮硬补必然失败
filter_drvs() {
	local drv json name
	TODO=()
	BLOCKED_NAMES=()
	SKIP_NONFOD=0
	SKIP_BLOCKED=0

	for drv in "${DRVS[@]}"; do
		[[ -n "${SEEN_DRV[$drv]:-}" ]] && continue
		json="$(json_of_drv "$drv")"
		if [[ -z "$json" ]]; then
			TODO+=("$drv")
			continue
		fi
		if ! is_fod <<<"$json"; then
			# 树结构的连带失败: 只计数, 不处理
			SKIP_NONFOD=$((SKIP_NONFOD + 1))
			SEEN_DRV[$drv]=1
			continue
		fi
		name="$(jq -r '.name // "?"' <<<"$json")"
		if ! inputs_present "$json"; then
			SKIP_BLOCKED=$((SKIP_BLOCKED + 1))
			BLOCKED_NAMES+=("$name")
			continue
		fi
		TODO+=("$drv")
	done

	if ((SKIP_NONFOD > 0)); then
		detail "${C_DIM}忽略 $SKIP_NONFOD 个非 FOD 派生 (被上游下载失败连带报错的, 不重复处理)${C_RST}"
	fi
	if ((SKIP_BLOCKED > 0)); then
		detail "${C_DIM}暂缓 $SKIP_BLOCKED 个派生 (输入还缺, 等上游补好后下一轮再动: ${BLOCKED_NAMES[*]})${C_RST}"
	fi
	return 0
}

process_drvs() {
	local total i=0 drv rc
	local -a failed=()
	local ok=0 ignored=0 bad=0 handled=0

	filter_drvs
	total=${#TODO[@]}

	if ((total > 0)); then
		info "待处理派生 $total 个 (并行 $JOBS)"
	fi

	if ((total == 0)); then
		OK=0
		IGNORED=0
		FAILED=0
		HANDLED=0
		FAILED_NAMES=()
		return 0
	fi

	if ((JOBS > 1 && total > 1)) && supports_wait_p; then
		local -A pid_of=()
		local -a rcs=()
		local next=0 running=0 pid idx
		((JOBS > total)) && JOBS=$total
		while ((next < total || running > 0)); do
			while ((running < JOBS && next < total)); do
				idx=$next
				next=$((next + 1))
				rcs[idx]="$TMPDIR_RUN/job.$idx.rc"
				info "[$((idx + 1))/$total] ${TODO[idx]##*/}"
				(
					prefetch_drv "${TODO[idx]}" 2>&1 | _prefix_lines "[$((idx + 1))]"
					printf '%s\n' "${PIPESTATUS[0]}" >"${rcs[idx]}"
				) &
				pid_of[$!]=$idx
				running=$((running + 1))
			done
			pid=""
			wait -n -p pid 2>/dev/null || true
			running=$((running - 1))
			idx="${pid_of[$pid]:-}"
			[[ -n "$idx" ]] || true
		done
		for ((i = 0; i < total; i++)); do
			rc="$(cat "${rcs[i]}" 2>/dev/null || echo 1)"
			case "$rc" in
			0)
				ok=$((ok + 1))
				handled=$((handled + 1))
				SEEN_DRV[${TODO[i]}]=1
				;;
			3)
				ignored=$((ignored + 1))
				handled=$((handled + 1))
				SEEN_DRV[${TODO[i]}]=1
				;;
			2)
				ignored=$((ignored + 1))
				SEEN_DRV[${TODO[i]}]=1
				;;
			*)
				bad=$((bad + 1))
				failed+=("${TODO[i]##*/}")
				;;
			esac
		done
	else
		for drv in "${TODO[@]}"; do
			i=$((i + 1))
			info "[$i/$total] ${drv##*/}"
			prefetch_drv "$drv"
			case $? in
			0)
				ok=$((ok + 1))
				handled=$((handled + 1))
				SEEN_DRV[$drv]=1
				;;
			3)
				ignored=$((ignored + 1))
				handled=$((handled + 1))
				SEEN_DRV[$drv]=1
				;;
			2)
				ignored=$((ignored + 1))
				SEEN_DRV[$drv]=1
				;;
			*)
				bad=$((bad + 1))
				failed+=("${drv##*/}")
				;;
			esac
		done
	fi

	OK=$ok
	IGNORED=$ignored
	FAILED=$bad
	HANDLED=$handled
	FAILED_NAMES=("${failed[@]}")
}

print_summary() {
	local t0="$1" ok="$2" ign="$3" bad="$4" blocked="${5:-0}"
	echo
	if ((DRY_RUN)); then
		info "dry-run: 可改写 $ok, 无需处理 $ign, 无法处理 $bad ${C_DIM}($(elapsed "$(date +%s.%N)" "$t0"))${C_RST}"
	else
		info "完成: 成功 $ok, 已存在/无需处理 $ign, 失败 $bad ${C_DIM}($(elapsed "$(date +%s.%N)" "$t0"))${C_RST}"
	fi
	if ((blocked)); then
		echo "暂缓 $blocked 个派生 (输入还缺, 等上游补好后再跑一次)"
	fi
	if ((bad)); then
		echo
		echo "没能自动处理的派生:"
		printf '  - %s\n' "${FAILED_NAMES[@]}"
		report_failure_hints
	fi
}

# ============================== 自检 ==============================
selftest() {
	local fails=0 got want rf
	# 用临时缓存目录, 免得真实的 dead/preferred 影响断言
	local save_cache="$CACHE_DIR" save_dead="$DEAD_FILE" save_pref="$PREF_FILE"
	CACHE_DIR="$TMPDIR_RUN/selftest-cache"
	DEAD_FILE="$CACHE_DIR/dead"
	PREF_FILE="$CACHE_DIR/preferred"
	mkdir -p "$CACHE_DIR"
	GH_PROXIES=("${ALL_GH_PROXIES[@]}")
	check() {
		local name="$1" want="$2" got="$3"
		if [[ "$want" == "$got" ]]; then
			printf '  %s✓%s %s\n' "$C_GRN" "$C_RST" "$name"
		else
			printf '  %s✗%s %s\n' "$C_RED" "$C_RST" "$name"
			printf '      want: %s\n      got : %s\n' "$want" "$got"
			fails=$((fails + 1))
		fi
	}

	build_rules

	check "golang" "https://goproxy.cn/x/@v/v1.info" \
		"$(url_candidates https://proxy.golang.org/x/@v/v1.info | head -n1)"
	check "pypi" "https://mirrors.tuna.tsinghua.edu.cn/pypi/web/x" \
		"$(url_candidates https://files.pythonhosted.org/x | head -n1)"
	check "pypi mirror scheme" "https://mirrors.tuna.tsinghua.edu.cn/pypi/web/packages/source/r/requests/requests-2.32.3.tar.gz" \
		"$(url_candidates mirror://pypi/r/requests/requests-2.32.3.tar.gz | head -n1)"
	check "npm" "https://registry.npmmirror.com/a/-/a-1.0.0.tgz" \
		"$(url_candidates https://registry.npmjs.org/a/-/a-1.0.0.tgz | head -n1)"
	check "node" "https://cdn.npmmirror.com/binaries/node/v20.0.0/node-v20.0.0-linux-x64.tar.xz" \
		"$(url_candidates https://nodejs.org/dist/v20.0.0/node-v20.0.0-linux-x64.tar.xz | head -n1)"
	check "crates" "https://mirrors.tuna.tsinghua.edu.cn/crates.io/crates/a/a-1.0.crate" \
		"$(url_candidates https://static.crates.io/crates/a/a-1.0.crate | head -n1)"
	check "huggingface" "https://hf-mirror.com/x/y/resolve/main/z" \
		"$(url_candidates https://huggingface.co/x/y/resolve/main/z | head -n1)"
	check "rust" "https://mirrors.ustc.edu.cn/rust-static/dist/x" \
		"$(url_candidates https://static.rust-lang.org/dist/x | head -n1)"
	check "golang dl" "https://golang.google.cn/dl/go1.23.tar.gz" \
		"$(url_candidates https://go.dev/dl/go1.23.tar.gz | head -n1)"
	check "github 前缀代理保留完整 URL" "1" \
		"$(url_candidates https://github.com/o/r/archive/v1.tar.gz | grep -c "^https://ghproxy.net/https://github.com/o/r/archive/v1.tar.gz$")"
	check "github 有 4+1 个候选" "5" \
		"$(url_candidates https://github.com/o/r/archive/v1.tar.gz | wc -l)"
	check "陌生站点原地址在首位" "https://unknown.example/a.tgz" \
		"$(url_candidates https://unknown.example/a.tgz | head -n1)"
	check "陌生站点仍有兜底" "5" \
		"$(url_candidates https://unknown.example/a.tgz | wc -l)"
	check "mirror://gnu" "https://mirrors.tuna.tsinghua.edu.cn/gnu/hello/hello-2.12.tar.gz" \
		"$(url_candidates mirror://gnu/hello/hello-2.12.tar.gz | head -n1)"

	# 规则文件解析 (TAB / 双空格 / 注释)
	rf="$TMPDIR_RUN/selftest-rules"
	printf 'https://tab.example/\thttps://tab.mirror/\nhttps://sp.example/  https://sp.mirror/\n# comment\n' >"$rf"
	local save_rules="$RULES_FILE"
	RULES_FILE="$rf"
	build_rules
	check "规则文件 TAB" "https://tab.mirror/x" "$(url_candidates https://tab.example/x | head -n1)"
	check "规则文件 双空格" "https://sp.mirror/x" "$(url_candidates https://sp.example/x | head -n1)"
	RULES_FILE="$save_rules"
	build_rules

	# FOD 判定
	check "FOD: 结构化 attrs" "yes" \
		"$(echo '{"name":"x","structuredAttrs":{"outputHash":"sha256-x"},"outputs":{"out":{"hash":"sha256-x"}}}' | { is_fod && echo yes || echo no; })"
	check "FOD: 普通 env" "yes" \
		"$(echo '{"name":"x","env":{"outputHash":"sha256-x"},"outputs":{"out":{}}}' | { is_fod && echo yes || echo no; })"
	check "非 FOD" "no" \
		"$(echo '{"name":"x","env":{},"outputs":{"out":{}}}' | { is_fod && echo yes || echo no; })"

	# URL 改写落到 JSON 里
	got="$(mirror_json '{"name":"x","env":{"url":"https://proxy.golang.org/a/@v/v1.info","outputHash":"sha256-x"},"outputs":{"out":{}}}' |
		jq -r '.env.urls[0]')"
	check "mirror_json 改写 url" "https://goproxy.cn/a/@v/v1.info" "$got"

	got="$(mirror_json '{"name":"x","env":{"url":"https://x.example/a"},"outputs":{"out":{}}}' |
		jq -r '.env.GOPROXY // "none"')"
	check "mirror_json 不误注入 GOPROXY" "none" "$got"

	# 镜像健康状态 / 命中排序
	GH_PROXIES=("${ALL_GH_PROXIES[@]}")
	mark_win "https://ghproxy.net/"
	mark_win "https://ghproxy.net/"
	mark_win "https://gh-proxy.com/"
	GH_PROXIES=("${ALL_GH_PROXIES[@]}")
	order_mirrors
	check "命中统计: 成功多的排最前" "https://ghproxy.net/" "${GH_PROXIES[0]}"
	mark_dead "https://ghfast.top/"
	GH_PROXIES=("${ALL_GH_PROXIES[@]}")
	order_mirrors
	check "死镜像被剔除" "0" "$(printf '%s\n' "${GH_PROXIES[@]}" | grep -c 'ghfast.top')"
	check "剔除后还剩 3 个" "3" "${#GH_PROXIES[@]}"
	mark_alive "https://ghfast.top/"
	GH_PROXIES=("${ALL_GH_PROXIES[@]}")
	order_mirrors
	check "复活后回到 4 个" "4" "${#GH_PROXIES[@]}"
	CACHE_DIR="$save_cache" DEAD_FILE="$save_dead" PREF_FILE="$save_pref"
	GH_PROXIES=("${ALL_GH_PROXIES[@]}")
	order_mirrors

	echo
	if ((fails)); then
		printf '%s自检失败: %d 项%s\n' "$C_RED" "$fails" "$C_RST"
		return 1
	fi
	printf '%s自检通过%s\n' "$C_GRN" "$C_RST"
	return 0
}

# ============================== 收集日志与派生 ==============================
run_cmd() {
	local -a penv=() full=()
	[[ -n "$PROXY" ]] && penv=(http_proxy="$PROXY" https_proxy="$PROXY" all_proxy="$PROXY")
	# git 侧加速: 用 GIT_CONFIG_* 环境变量临时注入 insteadOf, 不改用户配置
	if [[ -n "$GIT_PROXY" ]]; then
		local i=0 h
		for h in github.com raw.githubusercontent.com codeload.github.com gist.githubusercontent.com; do
			penv+=("GIT_CONFIG_KEY_$i=url.${GIT_PROXY}https://$h/.insteadOf"
				"GIT_CONFIG_VALUE_$i=https://$h/")
			i=$((i + 1))
		done
		penv+=("GIT_CONFIG_COUNT=$i")
	fi
	full=(env "${penv[@]}" "${CMD[@]}")
	info "执行: ${CMD[*]}"

	# 有终端时用 script(1) 分配伪终端: 否则 nh / nix 的进度界面会因为 stdout 是管道而
	# 退化成纯文本. script 同时把整段会话记进日志, .drv 照样能解析。
	if ((USE_PTY)); then
		local line
		line="$(printf '%q ' "${full[@]}")"
		script -q -e -c "$line" "$TMPDIR_RUN/log"
		return $?
	fi

	"${full[@]}" 2>&1 | tee "$TMPDIR_RUN/log"
	return "${PIPESTATUS[0]}"
}

collect_log() {
	if ((${#LOG_SRCS[@]})); then
		LOG="$TMPDIR_RUN/merged.log"
		cat "${LOG_SRCS[@]}" >"$LOG" 2>/dev/null || LOG="${LOG_SRCS[0]}"
	elif ((${#EXTRA_DRVS[@]})); then
		LOG="$TMPDIR_RUN/empty.log"
		: >"$LOG"
	else
		[[ -t 0 ]] && die "没拿到日志: 用 FAIL.log / *.drv / '-- 命令' 或管道喂给我 (见 -h)"
		LOG="$TMPDIR_RUN/stdin.log"
		cat >"$LOG"
	fi
}

collect_drvs() {
	local d pat='/nix/store/[a-z0-9]{32}-[^ "'"'"')]+\.drv'
	local -a raw=()
	local build_failed=0

	grep -qE 'Cannot build|build of .*\.drv.* failed|builder failed with exit code' "$LOG" 2>/dev/null && build_failed=1

	if ((ALL_FODS)); then
		# 主动模式: 连"计划要构建"里的 FOD 一起补
		mapfile -t raw < <(grep -ohE "$pat" "$LOG" 2>/dev/null || true)
	else
		# 只认报错行上的派生。"these N derivations will be built" 只是计划清单,
		# 里面的派生并没失败, 不该因为一个 FOD 失败就把整棵树都用镜像重跑一遍。
		mapfile -t raw < <(grep -E '(error|Cannot build|failed|failure)' "$LOG" 2>/dev/null |
			grep -ohE "$pat" || true)
		# 确实发生了构建失败, 但报错行没点名派生 -> 退回全篇扫描
		if ((${#raw[@]} == 0)) && ((build_failed)); then
			mapfile -t raw < <(grep -ohE "$pat" "$LOG" 2>/dev/null || true)
		fi
	fi

	mapfile -t DRVS < <(
		{
			printf '%s\n' ${raw[@]+"${raw[@]}"}
			((${#EXTRA_DRVS[@]})) && printf '%s\n' "${EXTRA_DRVS[@]}"
		} | sort -u | while read -r d; do [[ -e "$d" ]] && echo "$d"; done
	)
}

# nix 客户端自己拉源码 (flake input / fetchGit / tarball) 失败时的专门提示
fetch_side_hints() {
	local hosts ports
	grep -qiE "unable to download|Could not resolve host|TLS connect error|Failed to connect|fatal: unable to access|RPC failed|Connection reset by peer" "$LOG" 2>/dev/null || return 0

	hosts="$(grep -ohE 'https?://[^ "'"'"')/:]+' "$LOG" 2>/dev/null | sed 's|https\?://||' | sort -u | head -n6)"
	warn "这类是 nix 客户端自己拉源码 (flake input / fetchGit / tarball), 不是构建期下载:"
	warn "  没有派生可以改写, 镜像表对它无效 (substituters 也只管二进制缓存)。"
	warn "出问题的站点: ${hosts:-未知}"
	echo
	echo "  可行的办法:"
	echo "    0) 是 github 上的 flake input: nix-relay --flake-update   # 用前缀镜像改 flake.lock"
	echo "    1) 有本地代理时: nix-relay --proxy http://127.0.0.1:7890 ${CMD[*]:-<命令>}"
	echo "    2) 让 git 走 gh 前缀镜像 (只对 git/fetchGit 生效):"
	echo "         nix-relay --git-proxy https://ghproxy.net/ ${CMD[*]:-<命令>}    # 临时"
	echo "         nix-relay --git-config                                          # 打印永久配置"
	echo "    3) 把该 input 换成镜像 tar 包或本地 path:"
	echo "         nix flake lock --override-input <name> path:/path/to/checkout"
	ports="$(ss -ltn 2>/dev/null | grep -oE ':(7890|7891|1080|2080|8889)\b' | tr -d ':' | sort -u | tr '\n' ' ')"
	[[ -n "$ports" ]] && echo "  检测到本地代理端口: $ports"
	return 0
}

report_failure_hints() {
	local u urls_out hint
	urls_out="$(grep -ohE 'https?://[^ "'"'"')]+' "$LOG" 2>/dev/null | sed 's/[.,;]$//' | sort -u | head -n20)"
	[[ -n "$urls_out" ]] || return 0
	echo
	echo "日志里出现的下载地址:"
	while read -r u; do
		case "$u" in
		*proxy.golang.org* | *sum.golang.org*) hint="GOPROXY=$GO_MIRROR" ;;
		*pypi.org* | *pythonhosted.org*) hint="PYPI_MIRROR=$PYPI_MIRROR" ;;
		*registry.npmjs.org* | *nodejs.org*) hint="NPM_MIRROR=$NPM_MIRROR" ;;
		*crates.io* | *rust-lang.org*) hint="CRATES_MIRROR=$CRATES_MIRROR / rust-static" ;;
		*github.com* | *githubusercontent.com* | *gitlab.com* | *bitbucket.org*)
			hint="已内置前缀代理; 换镜像用 --github-proxy URL 或 GITHUB_MIRRORS"
			;;
		*) hint="没有内置镜像: 写进 $RULES_FILE 或加 --proxy URL" ;;
		esac
		printf '  %s\n    → %s\n' "$u" "$hint"
	done <<<"$urls_out"
}

# ============================== 附加功能 ==============================
# --doctor: 并行探测前缀代理, 把死的拉黑
doctor() {
	local m code ok=0 bad=0 tmp="$TMPDIR_RUN/doctor"
	local probe="https://raw.githubusercontent.com/torvalds/linux/master/README"
	local baseline
	baseline="$(curl -sS -o /dev/null -m 8 -w '%{http_code}' "https://goproxy.cn/golang.org/x/sys/@v/list" 2>/dev/null)" || baseline="000"
	if [[ "$baseline" != 2* ]]; then
		warn "本机网络看起来就不通 (goproxy.cn 探测返回 ${baseline}), 不更新拉黑列表"
		return 1
	fi
	: >"$tmp"
	info "探测 ${#ALL_GH_PROXIES[@]} 个前缀代理 (每个 8s 超时, 并行)"
	for m in "${ALL_GH_PROXIES[@]}"; do
		(
			code="$(curl -sS -o /dev/null -m 8 -w '%{http_code}' "${m}${probe}" 2>/dev/null)" || code="000"
			printf '%s\t%s\n' "$m" "${code:-000}" >>"$tmp"
		) &
	done
	wait
	while IFS=$'\t' read -r m code; do
		if [[ "$code" == 2* || "$code" == 3* || "$code" == 404 ]]; then
			mark_alive "$m"
			detail "${C_GRN}✓${C_RST} $m ${C_DIM}($code)${C_RST}"
			ok=$((ok + 1))
		else
			mark_dead "$m"
			detail "${C_RED}✗${C_RST} $m ${C_DIM}($code)${C_RST}"
			bad=$((bad + 1))
		fi
	done <"$tmp"
	info "可用 $ok, 不可用 $bad"
	((bad)) && detail "不可用的 ${DEAD_TTL}s 内自动跳过 (缓存 $DEAD_FILE)"
	return 0
}

# --git-config: git 拉 github 也走镜像 (flake input / fetchGit 用得上)
print_git_config() {
	local m
	info "把下面这些加到 ~/.gitconfig (一次就行), git 拉 github 就会走镜像:"
	for m in "${ALL_GH_PROXIES[@]}"; do
		printf '[url "%shttps://github.com/"]\n\tinsteadOf = https://github.com/\n' "$m"
	done
	printf '\n'
	info "一次性命令版 (推荐, 挑一个活着的镜像):"
	for m in "${ALL_GH_PROXIES[@]}"; do
		detail "git config --global url.\"${m}https://github.com/\".insteadOf https://github.com/"
	done
	info "注意: insteadOf 只作用于 git 协议; fetchurl 那种 URL 由本脚本负责, 不用改 nix 配置。"
}

# --plan: 先 nix build --dry-run 枚举闭包, 把缺输出的 FOD 提前补好
plan_collect() {
	((${#PLAN_TARGETS[@]})) ||
		die "--plan 需要 installable, 例: nix-relay --plan .#nixosConfigurations.<host>.config.system.build.toplevel"
	local plog="$TMPDIR_RUN/plan.log"
	info "预演闭包: nix build --dry-run --no-link ${PLAN_TARGETS[*]}"
	if ! nix build --dry-run --no-link --option download-attempts 1 --option connect-timeout 3 "${PLAN_TARGETS[@]}" >"$plog" 2>&1; then
		warn "预演失败, 日志末尾:"
		tail -n 12 "$plog" | sed 's/^/    /' >&2
		return 1
	fi
	local i d f
	local -a all=() keep=()
	mapfile -t all < <(grep -ohE '/nix/store/[a-z0-9]{32}-[^ "'"'"')]+\.drv' "$plog" | sort -u)
	DRVS=("${all[@]}")
	detail "闭包里需要构建 ${#DRVS[@]} 个派生"
	prepare_drv_jsons
	for i in "${!DRVS[@]}"; do
		d="${DRVS[i]}"
		f="${DRV_JSON_FILE[$d]:-}"
		[[ -n "$f" && -s "$f" ]] || continue
		jq -e '((.outputs // {}) | to_entries | any(.value.hash != null)) or
           (((.structuredAttrs // .env) // {}) | has("outputHash"))' "$f" >/dev/null 2>&1 || continue
		keep+=("$d")
	done
	DRVS=("${keep[@]}")
	detail "其中 FOD ${#DRVS[@]} 个"
	return 0
}

# 并行度默认值: 下载是 I/O 型, 取核数一半 (2..8)
default_jobs() {
	local cores
	if ((JOBS > 0)); then
		((JOBS > ${#DRVS[@]})) && JOBS=${#DRVS[@]}
		((JOBS < 1)) && JOBS=1
		return 0
	fi
	cores="$(nproc 2>/dev/null || echo 1)"
	JOBS=$((cores / 2))
	((JOBS < 2)) && JOBS=2
	((JOBS > 8)) && JOBS=8
	((JOBS > ${#DRVS[@]})) && JOBS=${#DRVS[@]}
	((JOBS < 1)) && JOBS=1
}


# ====================== --flake-update: 用镜像更新 flake.lock ======================
# nix flake update 走的是 nix 客户端自己的 fetcher (github: 走 curl 到 api.github.com /
# codeload.github.com), 没有派生可以改写, FOD 那套镜像引擎派不上用场。这里改成自己通过
# 前缀镜像问 GitHub API 拿分支最新 rev, 再从镜像下 tarball 算 narHash 写回 flake.lock。

_gh_api() { # $1=镜像前缀 $2=API 路径
	curl -fsSL --max-time 25 "${1}https://api.github.com${2}" 2>/dev/null
}

pick_api_mirror() {
	local m
	for m in "${GH_PROXIES[@]}"; do
		if [[ -n "$(_gh_api "$m" "/rate_limit")" ]]; then
			printf '%s\n' "$m"
			return 0
		fi
		detail "${C_DIM}镜像 $m 不能代理 GitHub API, 换下一个${C_RST}" >&2
	done
	return 1
}

resolve_gh_ref() { # $1=镜像 $2=owner $3=repo $4=ref (空=默认分支) -> "rev<TAB>epoch"
	local out sha lm path
	path="/repos/$2/$3/commits/${4:-HEAD}"
	out="$(_gh_api "$1" "$path")" || return 1
	sha="$(jq -r '.sha // empty' <<<"$out")"
	[[ -n "$sha" ]] || return 1
	lm="$(jq -r '.commit.committer.date // empty' <<<"$out")"
	printf '%s\t%s\n' "$sha" "$(date -d "$lm" +%s 2>/dev/null || echo 0)"
}

gh_nar_hash() { # $1=镜像 $2=owner $3=repo $4=rev
	local tmp top nar
	tmp="$(mktemp -d "$TMPDIR_RUN/nar.XXXXXX")"
	if ! curl -fsSL --max-time 900 -o "$tmp/a.tgz" "${1}https://github.com/$2/$3/archive/$4.tar.gz" 2>/dev/null; then
		rm -rf "$tmp"
		return 1
	fi
	mkdir -p "$tmp/x"
	if ! tar -xzf "$tmp/a.tgz" -C "$tmp/x" 2>/dev/null; then
		rm -rf "$tmp"
		return 1
	fi
	top="$(find "$tmp/x" -mindepth 1 -maxdepth 1 | head -n1)"
	if [[ -z "$top" ]]; then
		rm -rf "$tmp"
		return 1
	fi
	nar="$(nix hash path --type sha256 --sri "$top" 2>/dev/null)" || {
		rm -rf "$tmp"
		return 1
	}
	# 预放进 store: nix 的 fetchTree 看到 /nix/store/<narHash>-source 已存在就不会再联网
	# 去 github 下 tarball 了 (name 必须是 source)
	if ! nix store add-path --name source "$top" >/dev/null 2>&1; then
		warn "写入 store 失败 (nix 之后可能还得自己下载): $2/$3@${4:0:7}" >&2
	fi
	rm -rf "$tmp"
	printf '%s\n' "$nar"
}

declare -A GH_REF_CACHE=() # owner/repo@ref -> "sha<TAB>epoch"
declare -A GH_NAR_CACHE=() # owner/repo@rev -> narHash

mode_flake_update() {
	local lock="${LOCK_FILE:-flake.lock}" new mirror node owner repo ref rev_now sha lm nar line key
	local total=0 changed=0 updated=0 i running=0
	local -a nodes=() keys=() kowner=() krepo=() kref=()
	local -a todo_node=() todo_owner=() todo_repo=() todo_sha=() todo_lm=()
	local -a nkeys=() nowner=() nrepo=() nrev=()

	[[ -f "$lock" ]] || die "找不到 $lock (用 --lock-file 指定)"
	mirror="$(pick_api_mirror)" || die "所有前缀镜像都无法代理 api.github.com; 换 GITHUB_MIRRORS 或 --github-proxy"

	local want_json
	want_json="$(printf '%s\n' "${FLAKE_INPUT_FILTER[@]}" | jq -R -s 'split("\n") | map(select(length > 0))')"
	mapfile -t nodes < <(jq -r --argjson want "$want_json" '.nodes | to_entries[]
		| select(.value.locked.type == "github")
		| select(. as $e | ($want | length) == 0 or ($want | index($e.key)))
		| [ .key,
		    (.value.locked.owner // .value.original.owner // ""),
		    (.value.locked.repo // .value.original.repo // ""),
		    (.value.original.ref // .value.locked.ref // "") ] | @tsv' "$lock")
	total=${#nodes[@]}
	if ((total == 0)) && ((${#FLAKE_INPUT_FILTER[@]} > 0)); then
		warn "flake.lock 里没有匹配的 github 输入: ${FLAKE_INPUT_FILTER[*]}"
		warn "可用输入: $(jq -r '.nodes | to_entries[] | select(.value.locked.type == "github") | .key' "$lock" | paste -sd ' ' -)"
		return 1
	fi

	# 1) 去重 ref, 并发解析 (8 路)
	declare -A kseen=()
	for line in "${nodes[@]}"; do
		IFS=$'\t' read -r node owner repo ref <<<"$line"
		key="$owner/$repo@${ref:-HEAD}"
		if [[ ! -v "kseen[$key]" ]]; then
			kseen[$key]=${#keys[@]}
			keys+=("$key")
			kowner+=("$owner")
			krepo+=("$repo")
			kref+=("$ref")
		fi
	done
	for i in "${!keys[@]}"; do
		while ((running >= 8)); do
			wait -n 2>/dev/null || true
			running=$((running - 1))
		done
		(resolve_gh_ref "$mirror" "${kowner[i]}" "${krepo[i]}" "${kref[i]}" >"$TMPDIR_RUN/ref.$i" 2>/dev/null) &
		running=$((running + 1))
	done
	wait
	for i in "${!keys[@]}"; do
		line="$(cat "$TMPDIR_RUN/ref.$i" 2>/dev/null || true)"
		[[ -n "$line" ]] && GH_REF_CACHE["${keys[i]}"]="$line"
	done

	# 2) 比对, 挑出需要更新的
	new="$TMPDIR_RUN/flake.lock.new"
	cp "$lock" "$new"
	for line in "${nodes[@]}"; do
		IFS=$'\t' read -r node owner repo ref <<<"$line"
		key="$owner/$repo@${ref:-HEAD}"
		line="${GH_REF_CACHE[$key]:-}"
		if [[ -z "$line" ]]; then
			warn "解析失败, 跳过: $node ($key)"
			continue
		fi
		sha="${line%%$'\t'*}"
		lm="${line#*$'\t'}"
		rev_now="$(jq -r --arg n "$node" '.nodes[$n].locked.rev // empty' "$new")"
		if [[ "$sha" == "$rev_now" ]]; then
			detail "${C_GRN}✓${C_RST} $node 已是最新 (${sha:0:7})"
			continue
		fi
		info "$node: ${rev_now:0:7} → ${sha:0:7}  ${C_DIM}($owner/$repo@${ref:-默认分支})${C_RST}"
		changed=$((changed + 1))
		((DRY_RUN)) && continue
		todo_node+=("$node")
		todo_owner+=("$owner")
		todo_repo+=("$repo")
		todo_sha+=("$sha")
		todo_lm+=("$lm")
	done

	if ((DRY_RUN)); then
		echo
		info "dry-run: $total 个 github 输入, 需要更新 $changed 个 (用 $mirror)"
		return 0
	fi
	if ((changed == 0)); then
		echo
		info "$total 个 github 输入都已是最新 (用 $mirror)"
		return 0
	fi

	# 3) 去重 + 并发下载 tarball 算 narHash (4 路)
	declare -A nseen=()
	for i in "${!todo_node[@]}"; do
		key="${todo_owner[i]}/${todo_repo[i]}@${todo_sha[i]}"
		if [[ ! -v "nseen[$key]" ]]; then
			nseen[$key]=${#nkeys[@]}
			nkeys+=("$key")
			nowner+=("${todo_owner[i]}")
			nrepo+=("${todo_repo[i]}")
			nrev+=("${todo_sha[i]}")
		fi
	done
	running=0
	for i in "${!nkeys[@]}"; do
		while ((running >= 4)); do
			wait -n 2>/dev/null || true
			running=$((running - 1))
		done
		(gh_nar_hash "$mirror" "${nowner[i]}" "${nrepo[i]}" "${nrev[i]}" >"$TMPDIR_RUN/nar.$i" 2>/dev/null) &
		running=$((running + 1))
	done
	wait
	for i in "${!nkeys[@]}"; do
		nar="$(cat "$TMPDIR_RUN/nar.$i" 2>/dev/null || true)"
		[[ -n "$nar" ]] && GH_NAR_CACHE["${nkeys[i]}"]="$nar"
	done

	# 4) 写回 lock
	for i in "${!todo_node[@]}"; do
		node="${todo_node[i]}"
		owner="${todo_owner[i]}"
		repo="${todo_repo[i]}"
		sha="${todo_sha[i]}"
		lm="${todo_lm[i]}"
		key="$owner/$repo@$sha"
		nar="${GH_NAR_CACHE[$key]:-}"
		if [[ -z "$nar" ]]; then
			warn "从镜像取 tarball 失败, 跳过: $node ($owner/$repo@${sha:0:7})"
			continue
		fi
		if jq --arg n "$node" --arg rev "$sha" --arg nar "$nar" --argjson lm "${lm:-0}" '
			.nodes[$n].locked.rev = $rev
			| .nodes[$n].locked.narHash = $nar
			| if $lm > 0 then .nodes[$n].locked.lastModified = $lm else . end
		' "$new" >"$new.tmp" && mv "$new.tmp" "$new"; then
			updated=$((updated + 1))
		else
			warn "写回失败: $node"
		fi
	done

	echo
	if ((updated == 0)); then
		warn "没有更新任何输入 (下载或写入都失败了)"
		return 1
	fi
	cp "$lock" "$lock.nix-relay.bak"
	mv "$new" "$lock"
	info "已更新 $updated/$total 个输入, 备份: $lock.nix-relay.bak"
	info "对应源码已预放进 store (<narHash>-source), 直接 rebuild 不会再联网下 github"
}

# 识别被包裹的命令是不是 `nix flake update` / `nix flake lock --update`
# 是的话设 LOCK_FILE / FLAKE_INPUT_FILTER 并返回 0 —— 让 `nix-relay nix flake update`
# 这种顺手写法直接走镜像改 flake.lock, 不必记单独的 --flake-update。
detect_flake_update_cmd() {
	local i=0 n=${#CMD[@]} tok dir="" cmd="" want=0 saw_update=0
	((${#CMD[@]})) || return 1
	case "${CMD[0]##*/}" in
		sudo) i=1 ;;
	esac
	[[ "${CMD[i]##*/}" == nix ]] || return 1
	i=$((i + 1))
	FLAKE_INPUT_FILTER=()
	while ((i < n)); do
		tok="${CMD[i]}"
		case "$tok" in
		--flake) dir="${CMD[i + 1]:-}"; i=$((i + 2)) ;;
		--flake=*) dir="${tok#--flake=}"; i=$((i + 1)) ;;
		-f) dir="${CMD[i + 1]:-}"; i=$((i + 2)) ;;
		--update|-u) saw_update=1; i=$((i + 1)) ;;
		--override-input)
			# 两个参数, 跳过
			i=$((i + 3))
			;;
		flake)
			cmd="${CMD[i + 1]:-}"
			i=$((i + 2))
			;;
		-*) i=$((i + 1)) ;;
		*)
			if [[ "$cmd" == update ]] || [[ "$cmd" == lock && $saw_update == 1 ]]; then
				FLAKE_INPUT_FILTER+=("$tok")
			fi
			i=$((i + 1))
			;;
		esac
	done
	[[ "$cmd" == update ]] || [[ "$cmd" == lock && $saw_update == 1 ]] || return 1

	dir="${dir#path:}"
	dir="${dir%/}"
	[[ -z "$dir" || "$dir" == "." ]] && dir="."
	LOCK_FILE="$dir/flake.lock"
	return 0
}

# ============================== main ==============================
main() {
	parse_args "$@"
	require jq
	require nix
	require nix-store

	TMPDIR_RUN="$(mktemp -d)"
	# shellcheck disable=SC2064
	trap 'rm -rf "$TMPDIR_RUN"' EXIT
	trap 'kill "$(jobs -p)" 2>/dev/null; exit 130' INT TERM

	build_rules

	if ((PTY_FORCED == 0)) && [[ -t 1 || -t 2 ]] && command -v script >/dev/null; then
		USE_PTY=1
	fi

	case "$MODE" in
	list-rules)
		print_rules; exit 0
		;;
	selftest)
		selftest; exit $?
		;;
	doctor)
		require curl
		doctor; exit $?
		;;
	git-config)
		print_git_config; exit 0
		;;
	flake-update)
		require curl
		mode_flake_update; exit $?
		;;
	esac

	# `nix-relay nix flake update` 这类命令: 没有派生可改, 直接走镜像改 flake.lock
	if [[ -z "$MODE" || "$MODE" == run ]] && detect_flake_update_cmd; then
		require curl
		local frc=0
		mode_flake_update || frc=$?
		if ((frc == 0)); then
			info "已用镜像处理 flake 输入 (覆盖 github 类型; git/tarball 类型请用 --git-proxy)"
		fi
		exit "$frc"
	fi

	apply_nix_config

	local t0 round=0
	t0="$(date +%s.%N)"
	CMD_RC=1
	OK=0 IGNORED=0 FAILED=0 HANDLED=0

	# ---------- --plan: 先补 FOD, 再真构建 ----------
	if [[ "$MODE" == "plan" ]]; then
		plan_collect || exit 1
		if ((${#DRVS[@]} == 0)); then
			info "闭包里没有缺输出的 FOD, 不用预取"
			if ((FOLLOW)); then
				info "构建: nix build --no-link ${PLAN_TARGETS[*]}"
				nix build --no-link "${PLAN_TARGETS[@]}" && exit 0 || exit $?
			fi
			exit 0
		fi
		default_jobs
		process_drvs
		print_summary "$t0" "$OK" "$IGNORED" "$FAILED" "$SKIP_BLOCKED"
		if ((FAILED == 0)) && ((FOLLOW)) && ((DRY_RUN == 0)); then
			echo
			info "构建: nix build --no-link ${PLAN_TARGETS[*]}"
			nix build --no-link "${PLAN_TARGETS[@]}" && exit 0 || exit $?
		fi
		((FAILED == 0))
		return
	fi

	# ---------- 日志 / 派生模式: 单趟 ----------
	if ((${#CMD[@]} == 0)); then
		collect_log
		collect_drvs
		prepare_drv_jsons
		if ((${#DRVS[@]} == 0)); then
			warn "日志里没找到 .drv 路径, 没有可补救的对象。"
			if grep -q narinfo "$LOG" 2>/dev/null; then
				warn "看着像替代源(substituter)超时, 不是 FOD 问题: 用本脚本包住命令, 或加 --fallback。"
			fi
			fetch_side_hints
			return 1
		fi
		default_jobs
		process_drvs
		print_summary "$t0" "$OK" "$IGNORED" "$FAILED" "$SKIP_BLOCKED"
		((FAILED == 0))
		return
	fi

	# ---------- COMMAND 模式: 多轮 (跑命令 -> 补 FOD -> 重跑) ----------
	local gok=0 gign=0 gfail=0 ghandled=0 gblocked=0
	while :; do
		round=$((round + 1))
		((round > 1)) && info "第 $round/$ROUNDS 轮"
		CMD_RC=0
		run_cmd || CMD_RC=$?
		LOG="$TMPDIR_RUN/log"
		collect_drvs
		prepare_drv_jsons

		if ((${#DRVS[@]} == 0)); then
			((CMD_RC == 0)) && break
			warn "日志里没找到 .drv 路径, 没有可补救的对象。"
			if grep -q narinfo "$LOG" 2>/dev/null; then
				warn "看着像替代源(substituter)超时, 不是 FOD 问题: 换个替代源或加 --fallback。"
			fi
			break
		fi

		default_jobs
		process_drvs
		gok=$((gok + OK))
		gign=$((gign + IGNORED))
		gfail=$((gfail + FAILED))
		ghandled=$((ghandled + HANDLED))
		gblocked=$((gblocked + SKIP_BLOCKED))

		((CMD_RC == 0)) && break # 这轮命令已经成功
		((FAILED > 0)) && break  # 补不动, 再来一轮也没意义
		# 只有"这一轮真的往 store 里补进了新东西"才值得重跑。只是命中已有 FOD (rc=3)
		# 或日志里全是非 FOD 时, 命令的失败跟下载无关 (例如 switch 的激活步骤), 重跑没用。
		((OK > 0)) || break
		((FOLLOW)) || break # --no-follow: 只要包进 store
		((DRY_RUN)) && break
		((round < ROUNDS)) || break
		info "已补 $OK 个, 命令仍失败 → 再跑一轮, 可能还有下一个被卡住的 FOD"
	done

	print_summary "$t0" "$gok" "$gign" "$gfail" "$SKIP_BLOCKED"

	if ((CMD_RC != 0)); then
		if ((gfail > 0)); then
			: # print_summary 已经列过
		elif ((ghandled == 0)) && ((gblocked > 0)); then
			warn "有 $gblocked 个派生因为上游输入缺失被暂缓: 上游不在日志里, 需要先把它补上"
			warn "试试: nix-relay -v -- ${CMD[*]}"
		elif ((ghandled == 0)); then
			warn "失败与下载无关 (日志里的派生都不是 FOD, 或一个都没命中): 请直接看编译/求值报错。"
			warn "想看完整构造过程: nix-relay -v -- ${CMD[*]}"
		elif ((FOLLOW == 0)); then
			info "包已放进 store; 需要的话自己再跑一次: ${CMD[*]}"
		elif ((gok > 0)); then
			warn "补了 $gok 个 FOD, 但命令仍然失败 (已跑 $round 轮): 剩下的不是下载问题。"
		else
			warn "命令失败与下载无关 (日志里的 FOD 都已就绪): 请看上面的报错。"
		fi
	fi

	((gfail == 0 && CMD_RC == 0))
}

main "$@"
