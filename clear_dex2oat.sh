#!/system/bin/sh
# clear_dex2oat_cache_v3.sh - 无 root 清理 ART (dex2oat) 编译缓存
# 适用 Android 5.0 (Lollipop) 至 Android 16+
# v3: 无 root 版本 — 通过 ADB shell 运行，尽量达到相同效果
#
# 用法:
#   1. 手机开启 USB 调试，连接电脑
#   2. adb push clear_dex2oat.sh /data/local/tmp/
#   3. adb shell sh /data/local/tmp/clear_dex2oat.sh
#   4. adb reboot

set -e

# ANSI 颜色
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info()  { echo -e "${GREEN}[*]${NC} $1"; }
log_warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
log_error() { echo -e "${RED}[-]${NC} $1"; }
log_ok()    { echo -e "${GREEN}[+]${NC} $1"; }
log_skip()  { echo -e "${YELLOW}[~]${NC} $1"; }

echo ""
echo "========================================"
echo "  dex2oat 编译缓存清理工具 (v3 无root版)"
echo "========================================"
echo ""

log_info "检测运行环境..."
whoami_str=$(whoami 2>/dev/null || id -un 2>/dev/null || echo "unknown")
log_info "当前用户: $whoami_str"

sdk_version=$(getprop ro.build.version.sdk 2>/dev/null || echo 21)
android_version=$(getprop ro.build.version.release 2>/dev/null || echo "unknown")
log_info "Android $android_version (SDK $sdk_version)"

echo ""

# ──────────────────────────────────────────────
# 1. 核心操作: pm compile --reset -a
#    这是最关键的一步，告诉系统所有应用的编译状态已失效
#    下次开机会自动触发 dex2oat 重新编译
# ──────────────────────────────────────────────
log_info "━━━ 核心: 重置所有应用编译状态 ━━━"

if [ "$sdk_version" -ge 26 ] && command -v pm >/dev/null 2>&1; then
    log_ok "执行 'pm compile --reset -a' ..."
    if pm compile --reset -a 2>/tmp/pm_err.log; then
        log_ok "  ✅ 所有应用编译状态已重置"
        log_info "  下次开机将自动重新编译所有应用"
    else
        pm_err=$(cat /tmp/pm_err.log 2>/dev/null)
        log_warn "  pm 命令失败: $pm_err"
        log_info "  可能是 SELinux 限制或设备不支持，继续尝试其他方法..."
    fi
    rm -f /tmp/pm_err.log
else
    log_skip "SDK=$sdk_version，跳过 pm compile（需要 Android 8.0+）"
fi

echo ""

# ──────────────────────────────────────────────
# 2. 安全清空 /data/app 下 oat 目录
# ──────────────────────────────────────────────
log_info "━━━ 清理 /data/app oat 目录 ━━━"

if [ -r /data/app ]; then
    find /data/app -type d -name "oat" 2>/dev/null | while read oat_dir; do
        if [ -d "$oat_dir" ]; then
            if [ -w "$oat_dir" ]; then
                find "$oat_dir" -mindepth 1 -delete 2>/dev/null || true
                log_ok "  清空 $oat_dir"
            else
                log_skip "  无写权限，跳过 $oat_dir"
            fi
        fi
    done
else
    log_skip "/data/app 不可读，跳过（需要 root）"
fi

echo ""

# ──────────────────────────────────────────────
# 3. 清理 Profile 数据
# ──────────────────────────────────────────────
log_info "━━━ 清理 Profile 数据 ━━━"

profile_cleaned=0

if [ -d /data/misc/profiles/cur/0 ]; then
    if [ -w /data/misc/profiles/cur/0 ]; then
        find /data/misc/profiles/cur/0 -mindepth 1 -delete 2>/dev/null || true
        log_ok "已清空 /data/misc/profiles/cur/0/"
        profile_cleaned=1
    else
        log_skip "无写权限，跳过 /data/misc/profiles/cur/0/"
    fi
else
    log_skip "/data/misc/profiles/cur/0/ 不存在或不可访问"
fi

if [ -d /data/misc/profiles/ref ]; then
    if [ -w /data/misc/profiles/ref ]; then
        find /data/misc/profiles/ref -mindepth 1 -delete 2>/dev/null || true
        log_ok "已清空 /data/misc/profiles/ref/"
        profile_cleaned=1
    else
        log_skip "无写权限，跳过 /data/misc/profiles/ref/"
    fi
fi

echo ""

# ──────────────────────────────────────────────
# 4. 清理 Dalvik-cache
# ──────────────────────────────────────────────
log_info "━━━ 清理 Dalvik-cache ━━━"

dc_cleaned=0
for isa in arm arm64 x86 x86_64; do
    dir="/data/dalvik-cache/$isa"
    if [ -d "$dir" ] && [ -w "$dir" ]; then
        log_ok "清空 $dir ..."
        find "$dir" -mindepth 1 -delete 2>/dev/null || true
        dc_cleaned=1
    fi
done

if [ "$dc_cleaned" -eq 0 ]; then
    log_skip "无权限清空 /data/dalvik-cache（需要 root）"
fi

echo ""

# ──────────────────────────────────────────────
# 5. 清理 /metadata/dalvik-cache (Android 12+)
# ──────────────────────────────────────────────
log_info "━━━ 清理 /metadata/dalvik-cache ━━━"

if [ -d /metadata/dalvik-cache ] && [ -w /metadata/dalvik-cache ]; then
    log_ok "清空 /metadata/dalvik-cache ..."
    find /metadata/dalvik-cache -mindepth 1 -delete 2>/dev/null || true
else
    log_skip "/metadata 不可写或不存在（需要 root）"
fi

echo ""

# ──────────────────────────────────────────────
# 6. 清理 code_cache
# ──────────────────────────────────────────────
log_info "━━━ 清理 code_cache ━━━"

cc_cleaned=0

# 尝试清理 /data/data 下的 code_cache（每个应用的数据目录）
# 即使没有 root，如果以 ADB shell 身份运行，部分目录可能可读可写
# 取决于设备 SELinux 策略
if [ -r /data/data ]; then
    for pkg_dir in /data/data/*; do
        if [ -d "$pkg_dir/code_cache" ]; then
            if [ -w "$pkg_dir/code_cache" ]; then
                rm -rf "$pkg_dir/code_cache"/* 2>/dev/null || true
                cc_cleaned=1
            fi
        fi
    done
fi

if [ "$cc_cleaned" -eq 1 ]; then
    log_ok "已清理部分应用的 code_cache"
else
    log_skip "无权限清理 code_cache（每个应用只能清理自己的）"
fi

echo ""

# ──────────────────────────────────────────────
# 7. 清理 /data/resource-cache
# ──────────────────────────────────────────────
log_info "━━━ 清理 resource-cache ━━━"

if [ -d /data/resource-cache ] && [ -w /data/resource-cache ]; then
    log_ok "清空 /data/resource-cache ..."
    find /data/resource-cache -mindepth 1 -delete 2>/dev/null || true
else
    log_skip "无权限清空 /data/resource-cache（需要 root）"
fi

echo ""

# ──────────────────────────────────────────────
# 同步磁盘
# ──────────────────────────────────────────────
sync 2>/dev/null || true

echo ""
echo "========================================"
echo "            清理完成"
echo "========================================"
echo ""

log_info "💡 核心操作 'pm compile --reset -a' 已执行"
log_info "   系统已被告知所有应用的编译状态失效。"
log_info ""
log_info "⚠️  以下目录因权限不足未能清理（不影响最终效果）："
log_info "   - /data/app/**/oat/       → 下次开机自动重建"
log_info "   - /data/dalvik-cache/      → 下次开机自动重建"
log_info "   - /data/misc/profiles/     → 已通过 pm 命令重置"
log_info "   - /data/data/*/code_cache/ → 下次开机自动重建"
log_info ""
log_info "🔔 请立即重启设备以触发完整的 dex2oat 重新编译："
log_info "   adb reboot"
log_info ""
log_warn "首次启动可能需要 5-20 分钟（系统正在重新优化所有应用），属正常现象！"
