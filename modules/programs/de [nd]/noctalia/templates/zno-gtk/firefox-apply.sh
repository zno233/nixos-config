#!/usr/bin/env bash
# zno 用户模板：由 noctalia 的 post_hook 调用，把渲染好的按钮 CSS 和 SVG
# 复制到各个 Firefox/Zen profile 的 chrome/ 目录。
# 与原版 apply.sh 的区别：不直接改写 userChrome.css / user.js —— 这两个文件
# 由 home-manager（zen 模块）管理为只读软链；@import 也由 zen.nix 声明。
set -euo pipefail

config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
cache="${XDG_CACHE_HOME:-$HOME/.cache}"
buttons_css="$cache/noctalia/zno-gtk/firefox-buttons.css"

[ -f "$buttons_css" ] || exit 0

profiles=()
while IFS= read -r prefs; do
	profiles+=("$(dirname "$prefs")")
done < <(
	find \
		"$HOME/.mozilla/firefox" \
		"$HOME/.var/app/org.mozilla.firefox" \
		"$HOME/.zen" \
		"$HOME/.var/app/app.zen_browser.zen" \
		"$config_home/zen" \
		-maxdepth 6 -type f -name prefs.js 2>/dev/null
)

[ "${#profiles[@]}" -eq 0 ] && exit 0

for profile in "${profiles[@]}"; do
	chrome="$profile/chrome"
	mkdir -p "$chrome"

	# Flatpak browsers cannot read the host cache dir, so keep the CSS next to
	# userChrome.css and import it with a relative URL.
	target="$chrome/zno-buttons.css"
	if ! cmp -s "$buttons_css" "$target"; then
		cat "$buttons_css" >"$target"
	fi

	# The CSS references the button symbols relative to its own location.
	for svg in "$cache/noctalia/zno-gtk"/zno-*.svg; do
		[ -f "$svg" ] || continue
		name="$(basename "$svg")"
		if ! cmp -s "$svg" "$chrome/$name"; then
			cat "$svg" >"$chrome/$name"
		fi
	done
done
