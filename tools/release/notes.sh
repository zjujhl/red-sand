#!/bin/sh
# 输出 CHANGELOG.md 中某个版本的说明；没有写就报错，避免发布空白说明。
awk -v v="## $1" '$0==v{on=1;next} /^## /{on=0} on' "$(dirname "$0")/../../CHANGELOG.md" | sed '/./,$!d' | grep -q . || { echo "CHANGELOG.md 里没有 $1 的说明" >&2; exit 1; }
awk -v v="## $1" '$0==v{on=1;next} /^## /{on=0} on' "$(dirname "$0")/../../CHANGELOG.md" | sed '/./,$!d'
cat <<T

---

**网页版**：打开 <https://zjujhl.github.io/red-sand/>，或下载 \`RedSand-$1.html\` 双击用浏览器打开。请用电脑上的 Chrome 或 Edge。

**安装 Windows 版**：下载 \`RedSand-Setup.exe\`（浏览器拦截时下载 \`RedSand-Setup.zip\`，解压后运行），它会自动下载并安装最新版。也可以直接下载 \`RedSand-$1-windows.zip\` 解压后运行。需要 64 位 Windows 10/11 和支持 Vulkan 的显卡。提示“Windows 已保护你的电脑”时，点“更多信息 → 仍要运行”。联机时所有人的版本必须相同。
T
