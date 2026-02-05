#!/bin/sh
set -e

# 纯原生sh颜色输出，无任何兼容问题
info() { echo "\033[36m[INFO] $1\033[0m"; }
success() { echo "\033[32m[SUCCESS] $1\033[0m"; }
warn() { echo "\033[33m[WARN] $1\033[0m"; }
error() { echo "\033[31m[ERROR] $1\033[0m"; exit 1; }

input_domain() {
    echo ========================================================
    echo OpenLiteSpeed 官方环境快速部署脚本
    echo 核心：ols-docker-env+ModSec+存储卷+反向代理
    echo ========================================================
    echo ""
    read -p "请输入你的裸域名（如 example.com，无需加 www）：" RAW_DOMAIN
    [ -z "${RAW_DOMAIN}" ] && error "域名不能为空！"
    echo "${RAW_DOMAIN}" | grep -q "\." || error "域名格式错误，必须包含 . （示例：example.com）"
    
    # 域名替换（.→_），生成容器/存储卷/日志文件名
    DOMAIN_FOR_CONTAINER=$(echo "${RAW_DOMAIN}" | sed 's/\./_/g')
    CONTAINER_NAME="litespeed_${DOMAIN_FOR_CONTAINER}"
    VOLUME_NAME="www_${DOMAIN_FOR_CONTAINER}"
    LOG_FILE="./litespeed-${DOMAIN_FOR_CONTAINER}.log" # 部署日志文件
    WWW_DOMAIN="www.${RAW_DOMAIN}"
    VHOST_ROOT="/home/www/${RAW_DOMAIN}"
    DOC_ROOT="${VHOST_ROOT}/html"
    OLS_PROJECT_DIR="$PWD/ols-docker-env-${DOMAIN_FOR_CONTAINER}" # 绝对路径

    success "域名校验通过 → 裸域名：${RAW_DOMAIN} | WWW域名：${WWW_DOMAIN}"
    success "自动生成 → 容器名：${CONTAINER_NAME} | 存储卷：${VOLUME_NAME} | 日志文件：${LOG_FILE}"
}

check_deps() {
    info "检查基础依赖（git/docker）..."
    # 安装git - 不存在则安装，屏蔽所有输出
    if ! command -v git &> /dev/null; then
        warn "git 未安装，自动安装..."
        [ -x "$(command -v apt)" ] && apt update -y &> /dev/null && apt install git -y &> /dev/null
        [ -x "$(command -v yum)" ] && yum install git -y &> /dev/null
    fi
    # 安装docker - 不存在则安装，屏蔽所有输出
    if ! command -v docker &> /dev/null; then
        warn "docker 未安装，自动安装..."
        curl -fsSL https://get.docker.com | sh > /dev/null 2>&1
        systemctl daemon-reload &> /dev/null && systemctl start docker &> /dev/null && systemctl enable docker &> /dev/null
    fi
    # 最终校验
    command -v git &> /dev/null && command -v docker &> /dev/null || error "git/docker 安装失败，请手动安装后重试！"
    success "依赖检查完成（git/docker均已就绪）"
}

clone_ols_project() {
    info "拉取官方ols-docker-env项目【${OLS_PROJECT_DIR}】..."
    if [ -d "${OLS_PROJECT_DIR}" ]; then
        warn "项目目录已存在，拉取最新代码..."
        cd "${OLS_PROJECT_DIR}" && git pull &> /dev/null && cd - &> /dev/null || error "git拉取最新代码失败！"
    else
        git clone https://github.com/litespeedtech/ols-docker-env.git "${OLS_PROJECT_DIR}" &> /dev/null || error "git克隆项目失败！"
    fi
    [ -d "${OLS_PROJECT_DIR}" ] || error "项目目录创建失败！"
    success "官方项目拉取/更新完成"
}

create_volume() {
    info "创建Docker存储卷【${VOLUME_NAME}】..."
    # 不存在则创建存储卷
    docker volume ls | grep -q "${VOLUME_NAME}" || docker volume create "${VOLUME_NAME}" &> /dev/null
    info "初始化存储卷（创建html目录+测试页面）..."
    # 初始化存储卷，创建网站根目录和测试页
    docker run --rm -v "${VOLUME_NAME}:${VHOST_ROOT}" alpine sh -c "
    mkdir -p ${DOC_ROOT} && chmod -R 755 ${VHOST_ROOT}
    echo '<!DOCTYPE html><html><head><meta charset=\"UTF-8\"><title>${RAW_DOMAIN}</title><style>body{text-align:center;margin-top:80px;font-family:Arial;}</style></head><body><h1>部署成功！${RAW_DOMAIN}</h1><p>ModSec已开启 | 反向代理适配完成</p></body></html>' > ${DOC_ROOT}/index.html
    " &> /dev/null
    success "存储卷初始化完成 → 上传文件至存储卷html目录即可"
}

config_ols() {
    info "配置OLS（创建虚拟主机+开启ModSec+反向代理适配）..."
    [ -d "${OLS_PROJECT_DIR}" ] || error "官方项目目录【${OLS_PROJECT_DIR}】不存在！"
    cd "${OLS_PROJECT_DIR}" &> /dev/null || error "进入项目目录失败！"

    # 容器存在才清理，不存在则跳过，无错误输出
    if docker ps -a --filter "name=${CONTAINER_NAME}" | grep -q "${CONTAINER_NAME}"; then
        warn "同名容器已存在，停止并删除..."
        docker stop "${CONTAINER_NAME}" &> /dev/null && docker rm "${CONTAINER_NAME}" &> /dev/null
    fi

    # 创建OLS容器，无端口映射，强制开启ModSec，屏蔽所有输出
    docker run -d \
        --name "${CONTAINER_NAME}" \
        --restart always \
        --privileged=true \
        -v "${VOLUME_NAME}:${VHOST_ROOT}" \
        -v "$(pwd)/config:/usr/local/lsws/conf" \
        -v "$(pwd)/logs:/usr/local/lsws/logs" \
        -e DOMAIN="${RAW_DOMAIN},${WWW_DOMAIN}" \
        -e MODSEC=1 \
        litespeedtech/openlitespeed:latest &> /dev/null || error "OLS容器创建失败！"

    # 等待容器完全初始化（关键！避免exec连接失败）
    info "等待容器初始化...（5秒）"
    sleep 5

    # 配置虚拟主机，开启ModSec，仅监听内网80端口
    docker exec -it "${CONTAINER_NAME}" sh -c "
    cat > /usr/local/lsws/conf/vhosts/${RAW_DOMAIN}.conf << EOF
virtualhost ${RAW_DOMAIN} {
  vhroot ${VHOST_ROOT}
  docroot \$vhroot/html
  vhostDomain ${RAW_DOMAIN},${WWW_DOMAIN}
  modsecEnable 1
  listen 80 {
    address 127.0.0.1
    secure 0
    allowRemote 1
  }
  index {
    useServer 0
    indexFiles index.html,index.php
  }
}
EOF
    chown -R nobody:nobody ${VHOST_ROOT} /usr/local/lsws/conf /usr/local/lsws/logs
    /usr/local/lsws/bin/lswsctrl restart &> /dev/null
    " &> /dev/null || error "OLS虚拟主机配置失败！"

    # 切回原目录
    cd - &> /dev/null
    # 校验容器是否正常运行
    sleep 2
    if ! docker ps --filter "name=${CONTAINER_NAME}" --filter "status=running" | grep -q "${CONTAINER_NAME}"; then
        error "OLS容器启动失败！先执行：docker logs ${CONTAINER_NAME} 查看具体错误"
    fi
    success "OLS配置完成 → 虚拟主机+ModSec+反向代理适配全部就绪"
}

print_info() {
    # 拼接核心信息内容（用于输出+保存日志）
    INFO_CONTENT="=======================================================
部署时间：$(date +'%Y-%m-%d %H:%M:%S')
[SUCCESS] 🎉 部署全部完成！核心信息汇总 🎉
=======================================================
📦 核心标识（反向代理/文件上传关键）：
   容器名称（反向代理主机名）：${CONTAINER_NAME}
   Docker存储卷名（网站文件）：${VOLUME_NAME}
💾 网站目录关系：
   存储卷容器内挂载路径：${VHOST_ROOT}
   网站根目录（docroot）：${DOC_ROOT}
🔗 反向代理访问地址：http://${CONTAINER_NAME}:80
⚙️  常用操作命令（直接复制执行）：
   1. 进入存储卷上传文件：docker run --rm -it -v ${VOLUME_NAME}:${VHOST_ROOT} alpine sh
   2. 启动/停止容器：docker start ${CONTAINER_NAME} | docker stop ${CONTAINER_NAME}
   3. 修改OLS管理员密码：docker exec -it ${CONTAINER_NAME} /usr/local/lsws/admin/misc/admpass.sh
   4. 查看容器日志：docker logs -f ${CONTAINER_NAME}
   5. 重启OLS服务：docker exec -it ${CONTAINER_NAME} /usr/local/lsws/bin/lswsctrl restart
🔒 安全状态：ModSec已强制开启（默认防护规则）
======================================================="
    
    # 输出到控制台
    echo "${INFO_CONTENT}"
    # 追加保存到日志文件（关键：避免忘记信息）
    echo "${INFO_CONTENT}" >> "${LOG_FILE}"
    success "核心信息已保存至日志文件：\033[32m${LOG_FILE}\033[0m"
}

# 主执行流程
main() {
    clear
    input_domain
    check_deps
    clone_ols_project
    create_volume
    config_ols
    print_info
}

main
