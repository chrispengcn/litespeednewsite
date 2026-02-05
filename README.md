litespeednewsite.sh 脚本使用说明

一、脚本简介

本脚本用于快速部署 OpenLiteSpeed 官方环境，基于 ols-docker-env 项目，集成 ModSec 安全防护、Docker 独立存储卷、反向代理适配功能，支持交互输入域名，自动生成容器、存储卷及部署日志，全程自动化操作，无需复杂手动配置。

核心优势：极简操作、多域名兼容、无端口冲突、日志留存，适配 Ubuntu/CentOS 等主流 Linux 发行版。

二、核心功能

- 自动校验并安装 git、docker 基础依赖，无需手动部署环境；

- 交互输入裸域名，自动生成对应容器名（litespeed_域名_com）、存储卷名（www_域名_com）；

- 拉取 OpenLiteSpeed 官方 ols-docker-env 项目，自动配置虚拟主机、开启 ModSec 防护；

- 创建 Docker 独立存储卷，实现网站文件与容器解耦，删除容器不丢失网站数据；

- 容器仅监听内网 80 端口，适配反向代理，彻底避免端口冲突；

- 部署完成后自动生成日志文件（litespeed-域名_com.log），留存核心操作信息及命令；

- 支持多域名部署，多次执行脚本输入不同域名即可，无任何冲突。

三、使用步骤（极简 3 步）

1. 准备工作

确保服务器为 Linux 系统，拥有 root 权限（推荐使用 sudo 执行脚本），服务器可正常访问外网（用于拉取 git 项目、docker 镜像）。

2. 脚本部署

# 1. 新建并编辑脚本文件（复制脚本完整代码粘贴保存）
vi litespeednewsite.sh

# 2. 赋予脚本执行权限
sudo chmod +x litespeednewsite.sh

# 3. 执行脚本，按提示输入裸域名（无需加 www，如 dohomekitchen.com）
sudo sh litespeednewsite.sh

3. 交互操作

执行脚本后，将出现如下提示，输入裸域名并回车即可，后续流程全程自动化：

=======================================================
OpenLiteSpeed 官方环境快速部署脚本
核心：ols-docker-env+ModSec+存储卷+反向代理
=======================================================

请输入你的裸域名（如 example.com，无需加 www）：dohomekitchen.com

4. 部署验证

当控制台出现 [SUCCESS] 🎉 部署全部完成！核心信息汇总 🎉 提示，说明部署成功，同时会显示日志文件保存路径。

四、关键信息说明

1. 核心文件路径

- 脚本文件：litespeednewsite.sh（执行核心文件）；

- 部署日志：./litespeed-域名_com.log（核心信息、操作命令留存，忘记命令时可查看）；

- 网站根目录（容器内）：/home/www/域名/html（存储卷挂载路径，上传网站文件至此处）；

- 官方项目目录：./ols-docker-env-域名_com（存储 OLS 配置、日志文件）。

2. 常用操作命令（可直接从日志文件复制）

# 1. 进入存储卷，上传/修改网站文件
docker run --rm -it -v www_域名_com:/home/www/域名 alpine sh

# 2. 启动/停止 OLS 容器
docker start litespeed_域名_com
docker stop litespeed_域名_com

# 3. 修改 OLS 管理员密码（生产环境必做）
docker exec -it litespeed_域名_com /usr/local/lsws/admin/misc/admpass.sh

# 4. 查看容器运行日志（排查启动失败问题）
docker logs -f litespeed_域名_com

# 5. 重启 OLS 服务
docker exec -it litespeed_域名_com /usr/local/lsws/bin/lswsctrl restart

3. 反向代理配置（以 Nginx 为例）

部署完成后，需在反向代理服务器（如 Nginx）中配置如下规则，替换对应域名和容器名即可：

server {
    listen 80;
    server_name 域名 www.域名; # 替换为你的裸域名和 www 域名

    location / {
        proxy_pass http://litespeed_域名_com:80; # 替换为脚本生成的容器名
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}

配置完成后，重启 Nginx：sudo systemctl restart nginx，即可通过域名访问网站。

五、注意事项

- 脚本必须以 root 权限或 sudo 执行，否则会出现权限不足错误；

- 输入域名时，需输入裸域名（如 dohomekitchen.com），无需加 www 前缀，脚本会自动拼接 www 域名并绑定；

- 生产环境部署后，务必执行「修改 OLS 管理员密码」命令，替换默认密码，提升安全性；

- 若部署失败，可执行 docker logs litespeed_域名_com 查看容器启动错误，多数为网络问题（无法拉取 git 项目/镜像）；

- 网站文件上传后，无需重启容器，即时生效；删除容器时，存储卷不会自动删除，网站文件可留存。

六、问题排查

- 依赖安装失败：手动执行 apt install git docker-ce -y（Ubuntu）或 yum install git docker-ce -y（CentOS），安装完成后重新执行脚本；

- 容器启动失败：查看容器日志 docker logs litespeed_域名_com，排查镜像拉取失败或配置异常；

- 反向代理无法访问：检查容器是否正常运行，执行 ping litespeed_域名_com，确认 Docker 内网可解析容器 IP；

- 日志文件丢失：确认脚本执行目录，日志文件默认生成在脚本执行目录下，命名格式为 litespeed-域名_com.log。
