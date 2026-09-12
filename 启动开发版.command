#!/bin/bash
# 双击即可在终端里启动开发版（等价于 swift run）
cd "$(dirname "$0")"
echo "启动 Typing Land 开发版…（关闭此终端窗口或 Ctrl+C 退出）"
swift run TypingLand
