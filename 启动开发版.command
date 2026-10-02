#!/bin/bash
# 双击即可在终端里启动开发版（等价于 swift run）
cd "$(dirname "$0")/Packages/TypeStarMac"
echo "启动键盘星球（KeyboardPlanet，内部代号 TypeStar）开发版…（关闭此终端窗口或 Ctrl+C 退出）"
swift run TypeStar
