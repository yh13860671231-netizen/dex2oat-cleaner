# dex2oat-cleaner

无需 root 权限清理 Android 设备 dex2oat (ART) 编译缓存的工具。

## 原理

通过 `pm compile --reset -a` 命令告知 Android 系统所有应用的 AOT/JIT 编译状态已失效，重启后系统会自动重新编译所有应用，效果等同于物理删除 oat 缓存文件。

## 适用范围

- Android 5.0 ~ 16+
- **不需要 root 权限**
- 通过 ADB shell 执行

## 使用方法

```bash
# 1. 推送脚本到手机
adb push clear_dex2oat.sh /data/local/tmp/

# 2. 执行脚本
adb shell sh /data/local/tmp/clear_dex2oat.sh

# 3. 重启手机生效
adb reboot
```

## 注意事项

- 手机需开启 **USB 调试**（开发者选项）
- 首次启动可能需要 **5-20 分钟**（系统正在重新优化所有应用），属正常现象
- 如果手机未解锁/未 root，部分缓存目录（`/data/app/oat/`、`/data/dalvik-cache/` 等）无法直接删除，但通过 `pm compile --reset -a` 已标记失效，重启后会自动重建

## 与 root 版本的区别

| 操作 | root 版 | 无 root 版 |
|------|---------|-----------|
| pm compile --reset -a | ✅ | ✅ |
| 清理 /data/app oat | ✅ 直接删除 | ⚠️ 重启后自动重建 |
| 清理 dalvik-cache | ✅ 直接删除 | ⚠️ 重启后自动重建 |
| 清理 profiles | ✅ 直接删除 | ✅ pm 已重置 |
| 清理 code_cache | ✅ 全部清理 | ⚠️ 权限不足跳过 |

**最终效果相同** — 重启后所有应用都会重新进行 dex2oat 编译。
