#!/usr/bin/env bash
# zno 用户模板：把 gtk4-buttons.css / gtk4-extras.css 渲染成 GTK4 可直接引入的 CSS。
# 改写自 aohg-noctalia-themes：颜色改为读 Umbriel 的 [colors.title_bar]，
# 也就是 noctalia 生成的 ~/.config/umbriel/noctalia.toml（zno_palette 模板输出）。
set -euo pipefail

config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
template="$config_home/noctalia/templates/zno-gtk/gtk4-buttons.css"
umbriel_config="$config_home/umbriel/config.toml"
input_file="${XDG_CACHE_HOME:-$HOME/.cache}/noctalia/zno-gtk/gtk4-input.css"

read_toml() {
	local file="$1" section="$2" key="$3"
	[ -f "$file" ] || return 0
	awk -v target="[$section]" -v key="$key" '
        /^\[/ {
            in_section = ($0 == target)
            next
        }
        in_section && $0 ~ "^[[:space:]]*" key "[[:space:]]*=" {
            value = $0
            sub(/^[^=]*=[[:space:]]*/, "", value)
            sub(/[[:space:]]#.*$/, "", value)
            gsub(/^["'"'"']|["'"'"']$/, "", value)
            print value
            exit
        }
    ' "$file"
}

number() {
	case "$1" in
	'' | *[!0-9-]*) printf '%s' "${2:-0}" ;;
	*) printf '%s' "$1" ;;
	esac
}

# 窗口按钮调色板取 umbriel 的 [colors.title_bar]：主配置优先，其次是
# noctalia 写进 include 的 noctalia.toml。
palette() {
	local key="$1" default="$2" file value
	for file in "$umbriel_config" "$config_home/umbriel/noctalia.toml"; do
		value=$(read_toml "$file" "colors.title_bar" "$key")
		if [ -n "$value" ]; then
			printf '%s\n' "$value"
			return 0
		fi
	done
	printf '%s\n' "$default"
}

# 统一成 #RRGGBB / rgba()，GTK4 和 Firefox 都能直接解析。
css_color() {
	local color="$1" alpha
	case "$color" in
	\#[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f])
		alpha=$((16#${color:7:2}))
		if [ "$alpha" -eq 255 ]; then
			printf '#%s\n' "${color:1:6}"
		else
			printf 'rgba(%d, %d, %d, %s)\n' \
				"$((16#${color:1:2}))" \
				"$((16#${color:3:2}))" \
				"$((16#${color:5:2}))" \
				"$(awk -v a="$alpha" 'BEGIN { printf "%.3f", a / 255 }')"
		fi
		;;
	*) printf '%s\n' "$color" ;;
	esac
}

# umbriel 的按钮底板效果（src/scene/ssd_frame.cpp:updateColors）：
# 常态 alpha=0.85，hover 向对比色混 20%，按下再乘 0.8。
button_background() {
	local color="$1" state="$2"
	[ "$background" = "false" ] && {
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

# umbriel 的按钮符号不是图标文件，而是 cairo 画的几何路径
# （src/scene/title_bar_icon.cpp）。这里用同一组坐标生成 SVG。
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

height=$(number "$(read_toml "$umbriel_config" "appearance.title_bar" "height")" 28)
size=$(number "$(read_toml "$umbriel_config" "appearance.title_bar" "button_size")" -1)
gap=$(number "$(read_toml "$umbriel_config" "appearance.title_bar" "button_gap")" 8)
button_radius=$(number "$(read_toml "$umbriel_config" "appearance.title_bar" "button_corner_radius")" -1)
corner_radius=$(number "$(read_toml "$umbriel_config" "appearance" "corner_radius")" 10)

[ "$height" -lt 1 ] && height=28

# Mirrors titleBarButtonDiameter() in umbriel's src/scene/ssd_frame_geometry.cpp.
if [ "$size" -ge 0 ]; then
	[ "$size" -lt 1 ] && size=1
	[ "$size" -gt "$height" ] && size=$height
	diameter=$size
else
	diameter=$(((height + 1) / 2))
	[ "$diameter" -lt 8 ] && diameter=8
	if [ $(((height - diameter) % 2)) -ne 0 ]; then
		if [ "$diameter" -gt 8 ]; then
			diameter=$((diameter - 1))
		else
			diameter=$((diameter + 1))
		fi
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

# title_bar 的 symbol 与背景：背景关闭时按钮只画 symbol。symbol 默认一半按钮，
# 显隐按 button_glyph 的值控制。
background=$(read_toml "$umbriel_config" "appearance.title_bar" "button_background")
glyph=$(read_toml "$umbriel_config" "appearance.title_bar" "button_glyph")
[ -z "$background" ] && background=true
[ -z "$glyph" ] && glyph=hover

glyph_size=$(number "$(read_toml "$umbriel_config" "appearance.title_bar" "button_glyph_size")" -1)
if [ "$glyph_size" -lt 0 ]; then
	glyph_size=$(((diameter + 1) / 2))
fi
[ "$glyph_size" -lt 1 ] && glyph_size=1
[ "$glyph_size" -gt "$diameter" ] && glyph_size=$diameter

# 和 umbriel 一样：stroke 为负时取按钮的十二分之一。
glyph_stroke=$(awk -v s="$(read_toml "$umbriel_config" "appearance.title_bar" "button_glyph_stroke")" -v b="$diameter" \
	'BEGIN { if (s > 0) print s; else print b / 12 }')
read -r glyph_lo glyph_hi glyph_low < <(
	awk -v b="$diameter" -v g="$glyph_size" \
		'BEGIN { printf "%.3f %.3f %.3f\n", (b - g) / 2, (b + g) / 2, b / 2 + 0.4 * g }'
)

# 显隐：always 常显，hover 只在悬停/按下时显示，never 不显示。
if [ "$glyph" = "always" ]; then
	rest_visible=1
	hover_visible=1
elif [ "$glyph" = "never" ]; then
	rest_visible=0
	hover_visible=0
else
	rest_visible=0
	hover_visible=1
fi

# GTK4 的 CSS 不能直接加载 SVG；-gtk-recolor() 是它认的 SVG 加载写法。
glyph_image() {
	if [ "$2" = "1" ]; then printf '%s' "-gtk-recolor(url(\"$1\"))"; else printf 'none'; fi
}

if [ "$background" = "false" ]; then
	close_background=transparent
	maximize_background=transparent
	minimize_background=transparent
else
	close_background=$(button_background "$(palette close '#ff6b6bff')" normal)
	maximize_background=$(button_background "$(palette maximize '#7aa3ffff')" normal)
	minimize_background=$(button_background "$(palette minimize '#ffd166ff')" normal)
fi

# button_glyph=always（图标按钮）时常态不画底板，只在 hover/按下时出现。
if [ "$glyph" = "always" ]; then
	close_background=transparent
	maximize_background=transparent
	minimize_background=transparent
fi

# client_maximize="edges" 的最大化在 umbriel 里是 maximize-to-edges，窗口圆角为 0；
# "column" 是普通最大化，保留窗口圆角。
client_maximize=$(read_toml "$umbriel_config" "layout" "client_maximize")
if [ "$client_maximize" = "edges" ]; then
	maximized_radius="0px"
else
	maximized_radius=$css_radius
fi

# 标题栏底色决定 hover 背景往黑还是往白混。
read -r title_r title_g title_b < <(
	awk -v c="$(palette background '#292933ff')" 'BEGIN {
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

close_background_hover=$(button_background "$(palette close '#ff6b6bff')" hover)
maximize_background_hover=$(button_background "$(palette maximize '#7aa3ffff')" hover)
minimize_background_hover=$(button_background "$(palette minimize '#ffd166ff')" hover)
close_background_active=$(button_background "$(palette close '#ff6b6bff')" active)
maximize_background_active=$(button_background "$(palette maximize '#7aa3ffff')" active)
minimize_background_active=$(button_background "$(palette minimize '#ffd166ff')" active)

glyph_dir="$config_home/gtk-4.0/zno-glyphs"
mkdir -p "$glyph_dir"
glyph_svg close "$(palette close_glyph '#141419ff')" >"$glyph_dir/close.svg"
glyph_svg maximize "$(palette maximize_glyph '#141419ff')" >"$glyph_dir/maximize.svg"
glyph_svg minimize "$(palette minimize_glyph '#141419ff')" >"$glyph_dir/minimize.svg"
glyph_svg close "$(palette close_glyph_hover '#141419ff')" >"$glyph_dir/close-hover.svg"
glyph_svg maximize "$(palette maximize_glyph_hover '#141419ff')" >"$glyph_dir/maximize-hover.svg"
glyph_svg minimize "$(palette minimize_glyph_hover '#141419ff')" >"$glyph_dir/minimize-hover.svg"

mkdir -p "$(dirname "$input_file")"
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
	"$template" >"$input_file"

extras_template="$config_home/noctalia/templates/zno-gtk/gtk4-extras.css"
if [ -f "$extras_template" ]; then
	sed \
		-e "s/__ZNO_CORNER_RADIUS__/${corner_radius}/g" \
		"$extras_template" >"$(dirname "$input_file")/gtk4-extras-input.css"
fi

# 让 GTK 跟随 Noctalia 的明暗模式。
# 系统里没有 gsettings/dconf（Noctalia 内置的 sync_gtk_theme 会静默失败），
# 而 home-manager 生成的 settings.ini 又把深色写死，所以这里直接改 settings.ini。
# 由 pre_hook 传入 {{ mode }}；两个模板都会调用本脚本，函数本身是幂等的。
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

if [ "$#" -ge 1 ]; then
	sync_gtk_mode "$1"
fi

printf '%s\n' "$input_file"
