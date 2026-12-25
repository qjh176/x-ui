#!/bin/bash
# 生成 GitHub Pages 内容：安装脚本、安装包、xray 各版本。用法：build-site.sh 输出目录
set -euo pipefail
site="$1"

# 已实测能配合 0.3.2 面板的 xray 版本，新的在前；格式：版本 架构...
main_arch="64 arm64-v8a"
all_arch="${main_arch} 32 arm32-v7a arm32-v6 arm32-v5 riscv64 s390x ppc64le mips64le mips32le"
versions="
v26.12.22 ${all_arch}
v26.3.27 ${main_arch}
v25.12.8 ${main_arch}
v25.3.6 ${main_arch}
v24.12.31 ${main_arch}
v1.8.24 ${all_arch}
v1.8.4 ${main_arch}
v1.7.5 ${main_arch}
v1.6.1 ${main_arch}
v1.5.10 ${main_arch}
"

mkdir -p "${site}/xray"
cp -r install.sh x-ui.sh release "${site}/"

while read -r version archs; do
    [[ -z "${version}" ]] && continue
    mkdir -p "${site}/xray/${version}"
    for arch in ${archs}; do
        name="Xray-linux-${arch}.zip"
        url="https://github.com/XTLS/Xray-core/releases/download/${version}/${name}"
        file="${site}/xray/${version}/${name}"
        curl -fsSL --retry 5 --retry-all-errors -o "${file}" "${url}"
        want=$(curl -fsSL --retry 5 --retry-all-errors "${url}.dgst" | grep -iE 'sha(2-)?256' | grep -oE '[0-9a-f]{64}' | head -1)
        echo "${want}  ${file}" | sha256sum -c -
        echo "${version}" >> "${site}/xray/Xray-linux-${arch}.list"
    done
done <<< "${versions}"

# 面板读取的版本列表，格式与 GitHub 接口相同
for list in "${site}"/xray/*.list; do
    jq -R '{tag_name: .}' "${list}" | jq -s . > "${list%.list}.json"
    rm "${list}"
done

size=$(du -sm "${site}" | cut -f1)
echo "总大小：${size} MB"
[[ ${size} -lt 1000 ]] || { echo "超过 GitHub Pages 1GB 上限"; exit 1; }
