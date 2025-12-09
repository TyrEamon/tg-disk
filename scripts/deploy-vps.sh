#!/bin/bash
# VPS 一键部署脚本 for tg-disk
# 支持 Ubuntu 20.04+ / Debian 10+ / CentOS 8+

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# 配置变量
INSTALL_DIR="/opt/tg-disk"
SERVICE_NAME="tg-disk"
VERSION="latest"

echo -e "${GREEN}🚀 tg-disk VPS 一键部署脚本${NC}"
echo "=================================="

# 检查权限
if [[ $EUID -ne 0 ]]; then
   echo -e "${RED}错误: 此脚本需要 root 权限运行${NC}"
   echo "请使用: sudo $0"
   exit 1
fi

# 检测系统
detect_system() {
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        OS=$NAME
        VER=$VERSION_ID
    else
        echo -e "${RED}无法检测系统版本${NC}"
        exit 1
    fi
    
    echo -e "${YELLOW}检测到系统: $OS $VER${NC}"
}

# 安装依赖
install_dependencies() {
    echo -e "${YELLOW}📦 安装系统依赖...${NC}"
    
    case $OS in
        "Ubuntu"|"Debian"*)
            apt update
            apt install -y wget curl unzip nginx certbot python3-certbot-nginx
            ;;
        "CentOS"*|"Fedora"*)
            yum update -y
            yum install -y wget curl unzip nginx certbot python3-certbot-nginx
            ;;
        *)
            echo -e "${RED}不支持的系统: $OS${NC}"
            exit 1
            ;;
    esac
}

# 创建用户和目录
create_directories() {
    echo -e "${YELLOW}📁 创建应用目录...${NC}"
    
    # 创建应用用户
    if ! id "$SERVICE_NAME" &>/dev/null; then
        useradd -r -s /bin/false $SERVICE_NAME
        echo -e "${GREEN}✅ 创建用户: $SERVICE_NAME${NC}"
    fi
    
    # 创建目录
    mkdir -p $INSTALL_DIR
    chown $SERVICE_NAME:$SERVICE_NAME $INSTALL_DIR
    chmod 755 $INSTALL_DIR
}

# 下载应用
download_app() {
    echo -e "${YELLOW}⬇️ 下载 tg-disk...${NC}"
    
    # 获取最新版本
    if [ "$VERSION" = "latest" ]; then
        DOWNLOAD_URL=$(curl -s https://api.github.com/repos/Yohann0617/tg-disk/releases/latest | grep "browser_download_url.*linux-amd64" | cut -d '"' -f 4)
    else
        DOWNLOAD_URL="https://github.com/Yohann0617/tg-disk/releases/download/$VERSION/tg-disk-linux-amd64"
    fi
    
    cd $INSTALL_DIR
    wget -O tg-disk $DOWNLOAD_URL
    chmod +x tg-disk
    chown $SERVICE_NAME:$SERVICE_NAME tg-disk
    
    echo -e "${GREEN}✅ 下载完成${NC}"
}

# 配置文件
setup_config() {
    echo -e "${YELLOW}⚙️ 配置应用...${NC}"
    
    # 创建 .env 配置文件
    if [ ! -f "$INSTALL_DIR/.env" ]; then
        cat > $INSTALL_DIR/.env << 'EOF'
# tg-disk 配置文件
PORT=8080
BOT_TOKEN=your_bot_token_here
CHAT_ID=your_chat_id_here
ACCESS_PWD=your_secure_password
PROXY=
BASE_URL=
EOF
        chown $SERVICE_NAME:$SERVICE_NAME $INSTALL_DIR/.env
        chmod 600 $INSTALL_DIR/.env
        
        echo -e "${YELLOW}⚠️  请编辑 $INSTALL_DIR/.env 文件配置你的参数${NC}"
        echo "必需参数:"
        echo "  - BOT_TOKEN: Telegram Bot Token"
        echo "  - CHAT_ID: Telegram Chat ID"
        echo "  - ACCESS_PWD: 访问密码"
    fi
}

# 创建 systemd 服务
create_service() {
    echo -e "${YELLOW}🔧 创建系统服务...${NC}"
    
    cat > /etc/systemd/system/$SERVICE_NAME.service << EOF
[Unit]
Description=tg-disk Telegram File Storage Service
After=network.target

[Service]
Type=simple
User=$SERVICE_NAME
Group=$SERVICE_NAME
WorkingDirectory=$INSTALL_DIR
ExecStart=$INSTALL_DIR/tg-disk
Restart=always
RestartSec=5
Environment=PORT=8080

# 安全设置
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$INSTALL_DIR

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable $SERVICE_NAME
    
    echo -e "${GREEN}✅ 系统服务创建完成${NC}"
}

# 配置 Nginx
setup_nginx() {
    echo -e "${YELLOW}🌐 配置 Nginx...${NC}"
    
    # 检查是否已配置域名
    read -p "请输入域名 (留空跳过 Nginx 配置): " DOMAIN
    
    if [ -n "$DOMAIN" ]; then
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

    # SSL 配置 (Let's Encrypt)
    ssl_certificate /etc/letsencrypt/live/$DOMAIN/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$DOMAIN/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-RSA-AES256-GCM-SHA512:DHE-RSA-AES256-GCM-SHA512:ECDHE-RSA-AES256-GCM-SHA384:DHE-RSA-AES256-GCM-SHA384;
    ssl_prefer_server_ciphers off;
    ssl_session_cache shared:SSL:10m;

    # 安全头
    add_header X-Frame-Options DENY;
    add_header X-Content-Type-Options nosniff;
    add_header X-XSS-Protection "1; mode=block";

    location / {
        proxy_pass http://127.0.0.1:8080;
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
        
        echo -e "${GREEN}✅ Nginx 配置完成: https://$DOMAIN${NC}"
    else
        echo -e "${YELLOW}跳过 Nginx 配置，将直接使用端口 8080${NC}"
    fi
}

# 启动服务
start_service() {
    echo -e "${YELLOW}🚀 启动服务...${NC}"
    
    systemctl start $SERVICE_NAME
    systemctl status $SERVICE_NAME --no-pager
    
    # 检查服务状态
    if systemctl is-active --quiet $SERVICE_NAME; then
        echo -e "${GREEN}✅ 服务启动成功!${NC}"
        echo -e "${GREEN}🌐 访问地址: http://localhost:8080${NC}"
        if [ -n "$DOMAIN" ]; then
            echo -e "${GREEN}🌐 域名访问: https://$DOMAIN${NC}"
        fi
    else
        echo -e "${RED}❌ 服务启动失败，请检查日志${NC}"
        journalctl -u $SERVICE_NAME --no-pager
        exit 1
    fi
}

# 显示管理命令
show_commands() {
    echo -e "${GREEN}📋 常用管理命令:${NC}"
    echo "启动服务: systemctl start $SERVICE_NAME"
    echo "停止服务: systemctl stop $SERVICE_NAME"
    echo "重启服务: systemctl restart $SERVICE_NAME"
    echo "查看状态: systemctl status $SERVICE_NAME"
    echo "查看日志: journalctl -u $SERVICE_NAME -f"
    echo "编辑配置: nano $INSTALL_DIR/.env"
    echo ""
    echo -e "${YELLOW}⚠️  请先配置 $INSTALL_DIR/.env 文件，然后重启服务${NC}"
}

# 主函数
main() {
    detect_system
    install_dependencies
    create_directories
    download_app
    setup_config
    create_service
    setup_nginx
    start_service
    show_commands
    
    echo -e "${GREEN}🎉 部署完成!${NC}"
}

# 执行主函数
main "$@"