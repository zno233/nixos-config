#!/usr/bin/env bash
# zno 用户模板：生成 GTK4 窗口按钮 CSS/SVG，并把 gtk4-buttons.css /
# gtk4-extras.css / gtk4-imports.css 合并成一份可直接由 Mandara
# gtk_extension=gtk4 模板渲染的 CSS。
#
# 调色板由 Mandara 模板 hook 通过参数传入（取自当前 Mandara 调色板）：
#   $1 模式（dark/light）
#   $2 标题栏背景色（surface_container）
#   $3 关闭按钮底色（terminal_normal_red）
#   $4 最大化按钮底色（terminal_normal_yellow）
#   $5 最小化按钮底色（terminal_normal_green）
#   $6 窗口按钮字形颜色（terminal_background）
set -euo pipefail

mode="${1:-}"
title_background="${2:-#292933}"
close_color="${3:-#ff6b6b}"
maximize_color="${4:-#7aa3ff}"
minimize_color="${5:-#ffd166}"
glyph_color="${6:-#141419}"

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
cache_home="${XDG_CACHE_HOME:-$HOME/.cache}"
output_dir="$cache_home/mandara/zno-gtk"
input_file="$output_dir/gtk4-input.css"

# 原 Umbriel 的默认几何参数（height=28、gap=8、corner_radius=10、
# hover 时显示字形）；无 Umbriel 配置时这些值就是原来的默认渲染结果。
height=28
gap=8
button_radius=-1
corner_radius=10
button_background_enabled=true
glyph=hover
client_maximize=""

# 按钮底板效果（原 Umbriel src/scene/ssd_frame.cpp:updateColors）：
# 常态 alpha=0.85，hover 向对比色混 20%，按下再乘 0.8。
button_background() {
	local color="$1" state="$2"
	[ "$button_background_enabled" = "false" ] && {
		printf 'transparent'
		return
	}
	local r g b a
	r=$((16#${color:1:2}))
	g=$((16#${color:3:2}))
	b=$((16#${color:5:2}))
	if [ ${#color} -ge 9 ]; then
		a=$((16#${color:7:2}))
	else
		a=255
	fi
	if [ "$state" = "normal" ]; then
		alpha=$(awk -v a="$a" 'BEGIN { printf "%.3f", a / 255 * 0.85 }')
	else
		r=$(((4 * r + contrast) / 5))
		g=$(((4 * g + contrast) / 5))
		b=$(((4 * b + contrast) / 5))
		alpha=$(awk -v a="$a" 'BEGIN { printf "%.3f", a / 255 }')
		if [ "$state" = "active" ]; then
			r=$((r * 8 / 10))
			g=$((g * 8 / 10))
			b=$((b * 8 / 10))
		fi
	fi
	printf 'rgba(%d, %d, %d, %s)' "$r" "$g" "$b" "$alpha"
}

# 按钮符号不是图标文件，而是几何路径；这里用和原 Umbriel 相同的坐标生成 SVG。
svg_stroke() {
	local color="$1" alpha
	case "$color" in
	\#[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f])
		alpha=$((16#${color:7:2}))
		if [ "$alpha" -eq 255 ]; then
			printf 'stroke="#%s"' "${color:1:6}"
		else
			printf 'stroke="#%s" stroke-opacity="%s"' "${color:1:6}" \
				"$(awk -v a="$alpha" 'BEGIN { printf "%.3f", a / 255 }')"
		fi
		;;
	*) printf 'stroke="%s"' "$color" ;;
	esac
}

glyph_svg() {
	local shape="$1" color="$2" path
	case "$shape" in
	close)
		path="M $glyph_lo $glyph_lo L $glyph_hi $glyph_hi M $glyph_hi $glyph_lo L $glyph_lo $glyph_hi"
		;;
	maximize)
		path="M $glyph_lo $glyph_lo L $glyph_hi $glyph_lo L $glyph_hi $glyph_hi L $glyph_lo $glyph_hi Z"
		;;
	minimize)
		path="M $glyph_lo $glyph_low L $glyph_hi $glyph_low"
		;;
	esac
	printf '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s"><path d="%s" fill="none" %s stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"/></svg>\n' \
		"$diameter" "$diameter" "$diameter" "$diameter" "$path" "$(svg_stroke "$color")" "$glyph_stroke"
}

# Mirrors titleBarButtonDiameter() in umbriel's src/scene/ssd_frame_geometry.cpp.
diameter=$(((height + 1) / 2))
[ "$diameter" -lt 8 ] && diameter=8
if [ $(((height - diameter) % 2)) -ne 0 ]; then
	if [ "$diameter" -gt 8 ]; then
		diameter=$((diameter - 1))
	else
		diameter=$((diameter + 1))
	fi
fi

# button_corner_radius < 0 follows the window corner_radius; libadwaita caps the
# radius at half the button, which turns it into a circle.
[ "$button_radius" -lt 0 ] && button_radius=$corner_radius
if [ "$button_radius" -ge $((diameter / 2)) ]; then
	css_radius="9999px"
else
	css_radius="${button_radius}px"
fi

[ "$gap" -lt 0 ] && gap=8

# 派生值下限 15px：14 补到 15，15/16 保持
if [ "$diameter" -lt 15 ]; then
	diameter=15
fi
gap=$((gap + 1))

glyph_size=$(((diameter + 1) / 2))
[ "$glyph_size" -lt 1 ] && glyph_size=1
[ "$glyph_size" -gt "$diameter" ] && glyph_size=$diameter

# 原 Umbriel：stroke 为负时取按钮的十二分之一。
glyph_stroke=$(awk -v b="$diameter" 'BEGIN { print b / 12 }')
read -r glyph_lo glyph_hi glyph_low < <(
	awk -v b="$diameter" -v g="$glyph_size" \
		'BEGIN { printf "%.3f %.3f %.3f\n", (b - g) / 2, (b + g) / 2, b / 2 + 0.4 * g }'
)

# 显隐：always 常显，hover 只在悬停/按下时显示，never 不显示。
# 这里固定为原默认的 hover，因此常态不显示、hover/active 显示。
rest_visible=0
hover_visible=1

# GTK4 的 CSS 不能直接加载 SVG；-gtk-recolor() 是它认的 SVG 加载写法。
glyph_image() {
	if [ "$2" = "1" ]; then printf '%s' "-gtk-recolor(url(\"$1\"))"; else printf 'none'; fi
}

if [ "$button_background_enabled" = "false" ]; then
	close_background=transparent
	maximize_background=transparent
	minimize_background=transparent
else
	close_background=$(button_background "$close_color" normal)
	maximize_background=$(button_background "$maximize_color" normal)
	minimize_background=$(button_background "$minimize_color" normal)
fi

# 标题栏底色决定 hover 背景往黑还是往白混。
read -r title_r title_g title_b < <(
	awk -v c="$title_background" 'BEGIN {
        sub(/^#/, "", c)
        printf "%d %d %d\n", (length(c) >= 6 ? strtonum("0x" substr(c, 1, 2)) : 41),
            (length(c) >= 6 ? strtonum("0x" substr(c, 3, 2)) : 41),
            (length(c) >= 6 ? strtonum("0x" substr(c, 5, 2)) : 51)
    }'
)
if [ $((2126 * title_r + 7152 * title_g + 722 * title_b)) -lt 1275000 ]; then
	contrast=255
else
	contrast=0
fi

close_background_hover=$(button_background "$close_color" hover)
maximize_background_hover=$(button_background "$maximize_color" hover)
minimize_background_hover=$(button_background "$minimize_color" hover)
close_background_active=$(button_background "$close_color" active)
maximize_background_active=$(button_background "$maximize_color" active)
minimize_background_active=$(button_background "$minimize_color" active)

# client_maximize 为空时对应普通最大化，保留窗口圆角。
maximized_radius=$css_radius

glyph_dir="$config_home/gtk-4.0/zno-glyphs"
mkdir -p "$glyph_dir"
glyph_svg close "$glyph_color" >"$glyph_dir/close.svg"
glyph_svg maximize "$glyph_color" >"$glyph_dir/maximize.svg"
glyph_svg minimize "$glyph_color" >"$glyph_dir/minimize.svg"
glyph_svg close "$glyph_color" >"$glyph_dir/close-hover.svg"
glyph_svg maximize "$glyph_color" >"$glyph_dir/maximize-hover.svg"
glyph_svg minimize "$glyph_color" >"$glyph_dir/minimize-hover.svg"

mkdir -p "$output_dir"
{
	sed \
		-e "s|__ZNO_BUTTON_SIZE__|${diameter}|g" \
		-e "s|__ZNO_BUTTON_RADIUS__|${css_radius}|g" \
		-e "s|__ZNO_BUTTON_GAP__|${gap}|g" \
		-e "s|__ZNO_CLOSE_BACKGROUND__|${close_background}|g" \
		-e "s|__ZNO_MAXIMIZE_BACKGROUND__|${maximize_background}|g" \
		-e "s|__ZNO_MINIMIZE_BACKGROUND__|${minimize_background}|g" \
		-e "s|__ZNO_CLOSE_BACKGROUND_HOVER__|${close_background_hover}|g" \
		-e "s|__ZNO_MAXIMIZE_BACKGROUND_HOVER__|${maximize_background_hover}|g" \
		-e "s|__ZNO_MINIMIZE_BACKGROUND_HOVER__|${minimize_background_hover}|g" \
		-e "s|__ZNO_CLOSE_BACKGROUND_ACTIVE__|${close_background_active}|g" \
		-e "s|__ZNO_MAXIMIZE_BACKGROUND_ACTIVE__|${maximize_background_active}|g" \
		-e "s|__ZNO_MINIMIZE_BACKGROUND_ACTIVE__|${minimize_background_active}|g" \
		-e "s|__ZNO_MAXIMIZED_RADIUS__|${maximized_radius}|g" \
		-e "s|__ZNO_CLOSE_GLYPH_IMAGE__|$(glyph_image "zno-glyphs/close.svg" "$rest_visible")|g" \
		-e "s|__ZNO_MAXIMIZE_GLYPH_IMAGE__|$(glyph_image "zno-glyphs/maximize.svg" "$rest_visible")|g" \
		-e "s|__ZNO_MINIMIZE_GLYPH_IMAGE__|$(glyph_image "zno-glyphs/minimize.svg" "$rest_visible")|g" \
		-e "s|__ZNO_CLOSE_GLYPH_HOVER_IMAGE__|$(glyph_image "zno-glyphs/close-hover.svg" "$hover_visible")|g" \
		-e "s|__ZNO_MAXIMIZE_GLYPH_HOVER_IMAGE__|$(glyph_image "zno-glyphs/maximize-hover.svg" "$hover_visible")|g" \
		-e "s|__ZNO_MINIMIZE_GLYPH_HOVER_IMAGE__|$(glyph_image "zno-glyphs/minimize-hover.svg" "$hover_visible")|g" \
		"$script_dir/gtk4-buttons.css"
	printf '\n'
	sed \
		-e "s/__ZNO_CORNER_RADIUS__/${corner_radius}/g" \
		"$script_dir/gtk4-extras.css"
	printf '\n'
	cat "$script_dir/gtk4-imports.css"
} >"$input_file"

# 让 GTK 跟随 Mandara 的明暗模式。
# 系统里没有 gsettings/dconf，而 home-manager 生成的 settings.ini 又把深色写死，
# 所以这里直接改 settings.ini。由 pre_hook 传入 {{ mode }}。
sync_gtk_mode() {
	local mode="$1" theme scheme prefer
	case "$mode" in
	light)
		theme=adw-gtk3
		scheme=light
		prefer=false
		;;
	dark)
		theme=adw-gtk3-dark
		scheme=dark
		prefer=true
		;;
	*) return 0 ;;
	esac

	set_ini_key() {
		local file="$1" key="$2" value="$3"
		[ -f "$file" ] || return 0
		if grep -q "^${key}=" "$file"; then
			sed -i "s|^${key}=.*|${key}=${value}|" "$file"
		else
			printf '%s=%s\n' "$key" "$value" >>"$file"
		fi
	}

	set_ini_key "$config_home/gtk-3.0/settings.ini" gtk-theme-name "$theme"
	set_ini_key "$config_home/gtk-3.0/settings.ini" gtk-application-prefer-dark-theme "$prefer"
	set_ini_key "$config_home/gtk-4.0/settings.ini" gtk-interface-color-scheme "$scheme"
	set_ini_key "$config_home/gtk-4.0/settings.ini" gtk-application-prefer-dark-theme "$prefer"
	if [ -f "$HOME/.gtkrc-2.0" ]; then
		sed -i "s|^\(gtk-theme-name\)[[:space:]]*=.*|\1 = \"$theme\"|" "$HOME/.gtkrc-2.0"
	fi
}

if [ -n "$mode" ]; then
	sync_gtk_mode "$mode"
fi

printf '%s\n' "$input_file"
