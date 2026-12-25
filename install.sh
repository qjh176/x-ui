#!/bin/bash

red='\033[0;31m'
green='\033[0;32m'
yellow='\033[0;33m'
plain='\033[0m'

cur_dir=$(pwd)

# check root
[[ $EUID -ne 0 ]] && echo -e "${red}错误：${plain} 必须使用root用户运行此脚本！\n" && exit 1

# check os
if [[ -f /etc/redhat-release ]]; then
    release="centos"
elif cat /etc/issue | grep -Eqi "debian"; then
    release="debian"
elif cat /etc/issue | grep -Eqi "ubuntu"; then
    release="ubuntu"
elif cat /etc/issue | grep -Eqi "centos|red hat|redhat"; then
    release="centos"
elif cat /proc/version | grep -Eqi "debian"; then
    release="debian"
elif cat /proc/version | grep -Eqi "ubuntu"; then
    release="ubuntu"
elif cat /proc/version | grep -Eqi "centos|red hat|redhat"; then
    release="centos"
else
    echo -e "${red}未检测到系统版本，请联系脚本作者！${plain}\n" && exit 1
fi

# 处理器架构；64 位内核配 32 位系统时按 32 位安装
bits=$(getconf LONG_BIT 2>/dev/null)
little_endian=$(printf 'I' | od -An -to2 | grep -q '000111' && echo 1)
machine=$(uname -m)
arch=""
case "${machine}" in
x86_64 | x64 | amd64) [[ ${bits} == 32 ]] && arch="386" || arch="amd64" ;;
i386 | i486 | i586 | i686 | x86) arch="386" ;;
aarch64 | arm64) [[ ${bits} == 32 ]] && arch="armv7" || arch="arm64" ;;
armv8* | armv7* | armhf) arch="armv7" ;;
armv6*) arch="armv6" ;;
armv5*) arch="armv5" ;;
s390x | riscv64 | ppc64le) arch="${machine}" ;;
mips64 | mips64el) [[ ${little_endian} == 1 ]] && { [[ ${bits} == 32 ]] && arch="mipsle" || arch="mips64le"; } ;;
mips | mipsel) [[ ${little_endian} == 1 ]] && arch="mipsle" ;;
esac

if [[ -z "${arch}" ]]; then
    echo -e "${red}不支持的架构: ${machine}${plain}\n" && exit 1
fi

echo "架构: ${arch}"

os_version=""

# os version
if [[ -f /etc/os-release ]]; then
    os_version=$(awk -F'[= ."]' '/VERSION_ID/{print $3}' /etc/os-release)
fi
if [[ -z "$os_version" && -f /etc/lsb-release ]]; then
    os_version=$(awk -F'[= ."]+' '/DISTRIB_RELEASE/{print $2}' /etc/lsb-release)
fi

if [[ x"${release}" == x"centos" ]]; then
    if [[ ${os_version} -le 6 ]]; then
        echo -e "${red}请使用 CentOS 7 或更高版本的系统！${plain}\n" && exit 1
    fi
elif [[ x"${release}" == x"ubuntu" ]]; then
    if [[ ${os_version} -lt 16 ]]; then
        echo -e "${red}请使用 Ubuntu 16 或更高版本的系统！${plain}\n" && exit 1
    fi
elif [[ x"${release}" == x"debian" ]]; then
    if [[ ${os_version} -lt 8 ]]; then
        echo -e "${red}请使用 Debian 8 或更高版本的系统！${plain}\n" && exit 1
    fi
fi

install_base() {
    if [[ x"${release}" == x"centos" ]]; then
        yum install wget curl tar -y
    else
        apt update
        apt install wget curl tar -y
    fi
}

# 安装完成后设置账户名、密码、端口
config_after_install() {
    local config_confirm config_account config_password config_port
    echo -e "${yellow}出于安全考虑，安装/更新完成后需要强制修改端口与账户密码${plain}"
    read -p "确认是否继续?[y/n]: " config_confirm
    if [[ x"${config_confirm}" == x"y" || x"${config_confirm}" == x"Y" ]]; then
        while [[ -z "${config_account}" ]]; do
            read -p "请设置您的账户名: " config_account || return 1
        done
        echo -e "${yellow}您的账户名将设定为:${plain}${config_account}"
        while [[ -z "${config_password}" ]]; do
            read -r -p "请设置您的账户密码: " config_password || return 1
        done
        echo -e "${yellow}您的账户密码将设定为:${plain}${config_password}"
        while true; do
            read -p "请设置面板访问端口[1-65535]: " config_port || return 1
            [[ "${config_port}" =~ ^[1-9][0-9]{0,4}$ && ${config_port} -le 65535 ]] && break
            echo -e "${red}端口必须是 1-65535 的数字，请重新输入${plain}"
        done
        echo -e "${yellow}您的面板访问端口将设定为:${config_port}${plain}"
        echo -e "${yellow}确认设定,设定中${plain}"
        /usr/local/x-ui/x-ui setting -username "${config_account}" -password "${config_password}"
        echo -e "${yellow}账户密码设定完成${plain}"
        /usr/local/x-ui/x-ui setting -port "${config_port}"
        echo -e "${yellow}面板端口设定完成${plain}"
    else
        echo -e "${red}已取消设置。更新安装会保留原有设置；全新安装则为默认端口 54321，用户名和密码均为 admin，请及时修改${plain}"
    fi
}

# 固定安装的版本；所有文件只从本仓库下载
default_version="0.3.2"
repo="qjh176/x-ui"
repo_raw="https://raw.githubusercontent.com/${repo}/main"
repo_pages="https://${repo%/*}.github.io/${repo#*/}" # 支持只有 IPv6 的机器
repo_release="https://github.com/${repo}/releases/download"
repo_api="https://api.github.com/repos/${repo}/contents"

# 依次尝试各个地址，全部失败则等待后重试：download_file 保存位置 地址...
download_file() {
    local file="$1" try url
    shift
    for try in 1 2 3 4; do
        for url in "$@"; do
            echo -e "下载：${url}"
            rm -f "${file}"
            if fetch "${url}" "${file}" && check_file "${file}"; then
                return 0
            fi
            echo -e "${yellow}下载失败，继续重试${plain}"
            sleep 1
        done
        [[ ${try} -lt 4 ]] && sleep $((try * 3))
    done
    rm -f "${file}"
    return 1
}

# github.com 和 api.github.com 不支持 IPv6，机器没有 IPv4 时跳过
has_ipv4() {
    ! command -v ip >/dev/null 2>&1 || ip -4 route get 1.1.1.1 >/dev/null 2>&1
}

fetch() {
    if [[ "$1" == "${repo_api}"/* ]]; then
        wget --no-check-certificate -T 30 -t 1 --header="Accept: application/vnd.github.raw" -O "$2" "$1"
    else
        wget --no-check-certificate -T 30 -t 1 -O "$2" "$1"
    fi
}

# 检查下载的文件是否完整
check_file() {
    case "$1" in
    *.tar.gz) tar tzf "$1" >/dev/null 2>&1 ;;
    *) [[ -s "$1" ]] && bash -n "$1" 2>/dev/null ;;
    esac
}

install_x-ui() {
    last_version=${1:-${default_version}}
    echo -e "开始安装 x-ui v${last_version}"
    local package="x-ui-linux-${arch}.tar.gz"
    local path="release/${last_version}/${package}" raw urls
    raw="${repo_raw}/${path}"
    if has_ipv4; then
        urls=("${repo_release}/${last_version}/${package}" "${raw}" "${repo_api}/${path}" "${raw}")
    else
        urls=("${raw}" "${raw}" "${raw}" "${raw}" "${raw}" "${raw}")
    fi
    # 最后一个是备用下载站，前面全部失败才会用到
    if ! download_file "/usr/local/${package}" "${urls[@]}" "${repo_pages}/${path}"; then
        echo -e "${red}下载 x-ui v${last_version} 失败，请确保 ${repo} 仓库的 Releases 里有此版本，且服务器能够下载 Github 的文件${plain}"
        exit 1
    fi

    systemctl stop x-ui 2>/dev/null
    cd /usr/local/

    if [[ -e /usr/local/x-ui/ ]]; then
        rm /usr/local/x-ui/ -rf
    fi

    tar zxvf x-ui-linux-${arch}.tar.gz
    rm x-ui-linux-${arch}.tar.gz -f
    cd x-ui
    chmod +x x-ui bin/xray-linux-* x-ui.sh
    cp -f x-ui.service /etc/systemd/system/
    # 使用本仓库最新的管理脚本；下载失败则用安装包内自带的
    if ! download_file "/usr/bin/x-ui" "${repo_raw}/x-ui.sh" "${repo_raw}/x-ui.sh" "${repo_raw}/x-ui.sh" "${repo_raw}/x-ui.sh" "${repo_pages}/x-ui.sh"; then
        cp -f x-ui.sh /usr/bin/x-ui
    fi
    chmod +x /usr/bin/x-ui
    config_after_install
    systemctl daemon-reload
    systemctl enable x-ui
    systemctl start x-ui
    echo -e "${green}x-ui v${last_version}${plain} 安装完成，面板已启动，"
    echo -e ""
    echo -e "x-ui 管理脚本使用方法: "
    echo -e "----------------------------------------------"
    echo -e "x-ui              - 显示管理菜单 (功能更多)"
    echo -e "x-ui start        - 启动 x-ui 面板"
    echo -e "x-ui stop         - 停止 x-ui 面板"
    echo -e "x-ui restart      - 重启 x-ui 面板"
    echo -e "x-ui status       - 查看 x-ui 状态"
    echo -e "x-ui enable       - 设置 x-ui 开机自启"
    echo -e "x-ui disable      - 取消 x-ui 开机自启"
    echo -e "x-ui log          - 查看 x-ui 日志"
    echo -e "x-ui v2-ui        - 迁移本机器的 v2-ui 账号数据至 x-ui"
    echo -e "x-ui update       - 更新 x-ui 面板"
    echo -e "x-ui install      - 安装 x-ui 面板"
    echo -e "x-ui uninstall    - 卸载 x-ui 面板"
    echo -e "----------------------------------------------"
}

echo -e "${green}开始安装${plain}"
install_base
install_x-ui $1
