#!/bin/bash
# tg-disk VPS 快速部署脚本
# 针对 1核1.5GB6GB 配置优化

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 配置变量
INSTALL_DIR="/opt/tg-disk"
SERVICE_NAME="tg-disk"
BACKUP_DIR="/opt/tg-disk-backup-$(date +%Y%m%d-%H%M%S)"

# 显示欢迎信息
show_welcome() {
    echo -e "${GREEN}🚀 tg-disk VPS 快速部署脚本${NC}"
    echo -e "${BLUE}适用于 1核1.5GB6GB 配置的 VPS${NC}"
    echo "=================================="
    echo ""
}

# 检查系统要求
check_requirements() {
    echo -e "${YELLOW}📋 检查系统要求...${NC}"
    
    # 检查是否为 root
    if [[ $EUID -ne 0 ]]; then
        echo -e "${RED}错误: 此脚本需要 root 权限运行${NC}"
        echo "请使用: sudo $0"
        exit 1
    fi
    
    # 检查系统
    if ! command -v apt &> /dev/null; then
        echo -e "${RED}错误: 此脚本仅支持 Ubuntu/Debian 系统${NC}"
        exit 1
    fi
    
    # 检查内存
    MEMORY_GB=$(free -g | awk '/^Mem:/{print $2}')
    if [ "$MEMORY_GB" -lt 1 ]; then
        echo -e "${RED}错误: 内存不足，至少需要 1GB 内存${NC}"
        exit 1
    fi
    
    # 检查磁盘空间
    DISK_GB=$(df -BG / | awk 'NR==2{print $4}' | sed 's/G//')
    if [ "$DISK_GB" -lt 2 ]; then
        echo -e "${RED}错误: 磁盘空间不足，至少需要 2GB 可用空间${NC}"
        exit 1
    fi
    
    echo -e "${GREEN}✅ 系统要求检查通过${NC}"
    echo "  - 内存: ${MEMORY_GB}GB"
    echo "  - 磁盘: ${DISK_GB}GB 可用"
    echo ""
}

# 备份现有安装
backup_existing() {
    if [ -d "$INSTALL_DIR" ] || systemctl is-active --quiet $SERVICE_NAME 2>/dev/null; then
        echo -e "${YELLOW}💾 检测到现有安装，正在备份...${NC}"
        
        # 停止服务
        systemctl stop $SERVICE_NAME 2>/dev/null || true
        
        # 备份目录
        if [ -d "$INSTALL_DIR" ]; then
            mkdir -p "$BACKUP_DIR"
            cp -r "$INSTALL_DIR" "$BACKUP_DIR/"
        fi
        
        echo -e "${GREEN}✅ 备份完成: $BACKUP_DIR${NC}"
        echo ""
    fi
}

# 安装系统依赖
install_dependencies() {
    echo -e "${YELLOW}📦 安装系统依赖...${NC}"
    
    # 更新包列表
    apt update
    
    # 安装基础包
    apt install -y wget curl unzip htop git systemd nginx certbot python3-certbot-nginx
    
    # 安装监控工具 (可选)
    read -p "是否安装系统监控工具? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        apt install -y prometheus-node-exporter
        systemctl enable prometheus-node-exporter
        systemctl start prometheus-node-exporter
        echo -e "${GREEN}✅ 监控工具已安装 (端口: 9100)${NC}"
    fi
    
    echo -e "${GREEN}✅ 系统依赖安装完成${NC}"
    echo ""
}

# 下载和安装应用
install_app() {
    echo -e "${YELLOW}⬇️ 安装 tg-disk...${NC}"
    
    # 创建目录
    mkdir -p $INSTALL_DIR
    cd $INSTALL_DIR
    
    # 下载最新版本
    echo "正在下载最新版本..."
    DOWNLOAD_URL=$(curl -s https://api.github.com/repos/Yohann0617/tg-disk/releases/latest | grep "browser_download_url.*linux-amd64" | cut -d '"' -f 4)
    
    if [ -z "$DOWNLOAD_URL" ]; then
        echo -e "${RED}错误: 无法获取下载链接${NC}"
        exit 1
    fi
    
    wget -O tg-disk $DOWNLOAD_URL
    chmod +x tg-disk
    
    echo -e "${GREEN}✅ tg-disk 下载完成${NC}"
    echo ""
}

# 配置应用
configure_app() {
    echo -e "${YELLOW}⚙️ 配置 tg-disk...${NC}"
    
    # 检查是否已有配置
    if [ -f ".env" ]; then
        echo -e "${YELLOW}检测到现有配置文件${NC}"
        read -p "是否要重新配置? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            echo -e "${GREEN}跳过配置${NC}"
            return
        fi
    fi
    
    # 获取配置信息
    echo "请输入 tg-disk 配置信息："
    echo ""
    
    read -p "Bot Token: " BOT_TOKEN
    read -p "Chat ID: " CHAT_ID
    read -p "访问密码: " -s ACCESS_PWD
    echo
    read -p "服务端口 (8080): " PORT
    PORT=${PORT:-8080}
    
    read -p "代理地址 (可选): " PROXY
    read -p "外部访问 URL (可选): " BASE_URL
    
    # 创建配置文件
    cat > .env << EOF
PORT=$PORT
BOT_TOKEN=$BOT_TOKEN
CHAT_ID=$CHAT_ID
ACCESS_PWD=$ACCESS_PWD
PROXY=$PROXY
BASE_URL=$BASE_URL
EOF
    
    chmod 600 .env
    
    echo -e "${GREEN}✅ 配置完成${NC}"
    echo ""
}

# 创建系统服务
create_service() {
    echo -e "${YELLOW}🔧 创建系统服务...${NC}"
    
    # 创建服务文件
    cat > /etc/systemd/system/$SERVICE_NAME.service << EOF
[Unit]
Description=tg-disk Telegram File Storage Service
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=$INSTALL_DIR
ExecStart=$INSTALL_DIR/tg-disk
Restart=always
RestartSec=5
Environment=PORT=$PORT

# 资源限制 (针对 1.5GB 内存优化)
MemoryMax=512M
CPUQuota=50%

# 安全设置
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$INSTALL_DIR

[Install]
WantedBy=multi-user.target
EOF
    
    # 重新加载并启用服务
    systemctl daemon-reload
    systemctl enable $SERVICE_NAME
    
    echo -e "${GREEN}✅ 系统服务创建完成${NC}"
    echo ""
}

# 配置防火墙
configure_firewall() {
    echo -e "${YELLOW}🔥 配置防火墙...${NC}"
    
    # 检查 ufw 是否安装
    if command -v ufw &> /dev/null; then
        # 启用防火墙
        ufw --force enable
        
        # 允许 SSH
        ufw allow ssh
        
        # 允许 HTTP/HTTPS
        ufw allow 80/tcp
        ufw allow 443/tcp
        
        # 允许应用端口 (仅本地)
        # ufw allow from 127.0.0.1 to any port $PORT/tcp
        
        echo -e "${GREEN}✅ 防火墙配置完成${NC}"
        echo "  - SSH: 允许"
        echo "  - HTTP(80): 允许"
        echo "  - HTTPS(443): 允许"
    else
        echo -e "${YELLOW}⚠️  ufw 未安装，跳过防火墙配置${NC}"
    fi
    echo ""
}

# 启动服务
start_service() {
    echo -e "${YELLOW}🚀 启动 tg-disk 服务...${NC}"
    
    # 启动服务
    systemctl start $SERVICE_NAME
    
    # 等待启动
    sleep 5
    
    # 检查状态
    if systemctl is-active --quiet $SERVICE_NAME; then
        echo -e "${GREEN}✅ 服务启动成功!${NC}"
        
        # 显示访问信息
        SERVER_IP=$(curl -s ifconfig.me)
        echo ""
        echo -e "${BLUE}🌐 访问信息:${NC}"
        echo "  - 本地访问: http://localhost:$PORT"
        echo "  - 外网访问: http://$SERVER_IP:$PORT"
        
        # 检查 Nginx 是否安装
        if systemctl is-active --quiet nginx; then
            echo "  - Nginx 状态: 运行中"
        else
            echo "  - Nginx 状态: 未运行"
        fi
    else
        echo -e "${RED}❌ 服务启动失败${NC}"
        echo "查看日志: journalctl -u $SERVICE_NAME --no-pager"
        exit 1
    fi
    echo ""
}

# 配置 Nginx (可选)
configure_nginx() {
    read -p "是否配置 Nginx 反向代理和 HTTPS? (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        echo -e "${YELLOW}跳过 Nginx 配置${NC}"
        return
    fi
    
    echo -e "${YELLOW}🌐 配置 Nginx...${NC}"
    
    # 获取域名
    read -p "请输入域名: " DOMAIN
    
    if [ -z "$DOMAIN" ]; then
        echo -e "${RED}域名不能为空${NC}"
        return
    fi
    
    # 创建 Nginx 配置
    cat > /etc/nginx/sites-available/$SERVICE_NAME << EOF
server {
    listen 80;
    server_name $DOMAIN;
    
    # 重定向到 HTTPS
    return 301 https://\$server_name\$request_uri;
}

server {
    listen 443 ssl http2;
    server_name $DOMAIN;

    # SSL 配置
    ssl_certificate /etc/letsencrypt/live/$DOMAIN/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$DOMAIN/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers off;

    location / {
        proxy_pass http://127.0.0.1:$PORT;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        
        # 大文件上传优化
        client_max_body_size 0;
        proxy_read_timeout 300s;
        proxy_connect_timeout 75s;
        proxy_send_timeout 300s;
    }
}
EOF
    
    # 启用站点
    ln -sf /etc/nginx/sites-available/$SERVICE_NAME /etc/nginx/sites-enabled/
    
    # 测试 Nginx 配置
    nginx -t
    
    # 获取 SSL 证书
    echo -e "${YELLOW}🔒 获取 SSL 证书...${NC}"
    certbot --nginx -d $DOMAIN --non-interactive --agree-tos --email admin@$DOMAIN
    
    # 重载 Nginx
    systemctl reload nginx
    
    echo -e "${GREEN}✅ Nginx 配置完成${NC}"
    echo "  - HTTPS 访问: https://$DOMAIN"
    echo ""
}

# 显示系统信息
show_system_info() {
    echo -e "${BLUE}📊 系统信息:${NC}"
    echo "  - CPU 核心数: $(nproc)"
    echo "  - 内存总量: $(free -h | awk '/^Mem:/{print $2}')"
    echo "  - 可用内存: $(free -h | awk '/^Mem:/{print $7}')"
    echo "  - 磁盘使用: $(df -h / | awk 'NR==2{print $3"/"$2" ("$5")"}')"
    echo "  - 系统负载: $(uptime | awk -F'load average:' '{print $2}')"
    echo ""
}

# 显示管理命令
show_commands() {
    echo -e "${BLUE}📋 常用管理命令:${NC}"
    echo "  - 启动服务: systemctl start $SERVICE_NAME"
    echo "  - 停止服务: systemctl stop $SERVICE_NAME"
    echo "  - 重启服务: systemctl restart $SERVICE_NAME"
    echo "  - 查看状态: systemctl status $SERVICE_NAME"
    echo "  - 查看日志: journalctl -u $SERVICE_NAME -f"
    echo "  - 编辑配置: nano $INSTALL_DIR/.env"
    echo "  - 系统监控: htop"
    echo ""
    
    echo -e "${BLUE}🔧 系统优化建议:${NC}"
    echo "  - 查看资源使用: htop"
    echo "  - 查看磁盘使用: df -h"
    echo "  - 查看网络连接: netstat -tlnp"
    echo "  - 清理系统: apt autoremove && apt autoclean"
    echo ""
}

# 完成信息
show_completion() {
    echo -e "${GREEN}🎉 部署完成!${NC}"
    echo "=================================="
    
    # 再次显示访问信息
    SERVER_IP=$(curl -s ifconfig.me)
    echo -e "${BLUE}🌐 访问地址:${NC}"
    echo "  - HTTP: http://$SERVER_IP:$PORT"
    
    if systemctl is-active --quiet nginx && [ -f "/etc/letsencrypt/live" ]; then
        DOMAIN=$(grep -r "server_name" /etc/nginx/sites-enabled/$SERVICE_NAME | head -1 | awk '{print $2}' | tr -d ';')
        if [ -n "$DOMAIN" ]; then
            echo "  - HTTPS: https://$DOMAIN"
        fi
    fi
    
    echo ""
    echo -e "${YELLOW}⚠️  重要提醒:${NC}"
    echo "  1. 请保存好你的配置文件: $INSTALL_DIR/.env"
    echo "  2. 定期备份重要数据"
    echo "  3. 监控系统资源使用情况"
    echo "  4. 及时更新系统和安全补丁"
    echo ""
    
    echo -e "${GREEN}🚀 开始使用 tg-disk 吧!${NC}"
}

# 主函数
main() {
    show_welcome
    check_requirements
    backup_existing
    install_dependencies
    install_app
    configure_app
    create_service
    configure_firewall
    start_service
    configure_nginx
    show_system_info
    show_commands
    show_completion
}

# 错误处理
trap 'echo -e "${RED}❌ 部署过程中出现错误${NC}"; exit 1' ERR

# 执行主函数
main "$@"