# tg-disk VPS 部署指南 (1核1.5GB配置)

## 🖥️ 服务器配置分析

你的 VPS 配置：
- **CPU**: 1核 ✅ (满足需求，推荐2核)
- **内存**: 1.5GB ✅ (充足，推荐1GB)
- **存储**: 6GB ✅ (足够，推荐10GB)
- **系统**: 推荐 Ubuntu 20.04+ / Debian 10+

### 资源使用预估
- **空闲状态**: CPU <1%, 内存 ~50MB, 存储 ~100MB
- **正常负载**: CPU 5-15%, 内存 100-200MB, 存储 500MB-1GB
- **高峰负载**: CPU 20-30%, 内存 300MB, 存储 1-2GB

## 🚀 快速部署 (推荐)

### 方法一：使用自动部署脚本 (最简单)

```bash
# 1. 下载部署脚本
wget https://raw.githubusercontent.com/Yohann0617/tg-disk/main/scripts/deploy-vps.sh

# 2. 添加执行权限
chmod +x deploy-vps.sh

# 3. 运行自动部署
sudo ./deploy-vps.sh
```

### 方法二：手动部署 (完全控制)

#### 步骤 1: 连接服务器并更新系统
```bash
# SSH 连接到你的 VPS
ssh root@your-server-ip

# 更新系统
sudo apt update && sudo apt upgrade -y

# 安装必要工具
sudo apt install -y wget curl unzip htop git
```

#### 步骤 2: 下载和配置 tg-disk
```bash
# 创建应用目录
sudo mkdir -p /opt/tg-disk
cd /opt/tg-disk

# 下载最新版本
sudo wget https://github.com/Yohann0617/tg-disk/releases/latest/download/tg-disk-linux-amd64
sudo chmod +x tg-disk-linux-amd64

# 创建配置文件
sudo nano .env
```

在 `.env` 文件中填入以下内容：
```bash
# tg-disk 配置
PORT=8080
BOT_TOKEN=你的_BOT_TOKEN
CHAT_ID=你的_CHAT_ID
ACCESS_PWD=你的访问密码
PROXY=  # 可选，如果需要代理
BASE_URL=https://你的域名或IP  # 可选
```

#### 步骤 3: 创建系统服务
```bash
# 创建 systemd 服务文件
sudo nano /etc/systemd/system/tg-disk.service
```

填入以下内容：
```ini
[Unit]
Description=tg-disk Telegram File Storage Service
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/tg-disk
ExecStart=/opt/tg-disk/tg-disk-linux-amd64
Restart=always
RestartSec=5
Environment=PORT=8080

[Install]
WantedBy=multi-user.target
```

#### 步骤 4: 启动服务
```bash
# 重新加载 systemd
sudo systemctl daemon-reload

# 启用并启动服务
sudo systemctl enable tg-disk
sudo systemctl start tg-disk

# 检查服务状态
sudo systemctl status tg-disk
```

## 🌐 配置域名和HTTPS (可选但推荐)

### 步骤 5: 安装和配置 Nginx
```bash
# 安装 Nginx
sudo apt install -y nginx

# 创建站点配置
sudo nano /etc/nginx/sites-available/tg-disk
```

填入 Nginx 配置：
```nginx
server {
    listen 80;
    server_name your-domain.com;  # 替换为你的域名
    
    # 重定向到 HTTPS
    return 301 https://$server_name$request_uri;
}

server {
    listen 443 ssl http2;
    server_name your-domain.com;  # 替换为你的域名

    # SSL 证书配置 (稍后会自动配置)
    ssl_certificate /etc/letsencrypt/live/your-domain.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/your-domain.com/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        
        # 大文件上传优化
        client_max_body_size 0;
        proxy_read_timeout 300s;
        proxy_connect_timeout 75s;
    }
}
```

### 步骤 6: 获取SSL证书
```bash
# 安装 Certbot
sudo apt install -y certbot python3-certbot-nginx

# 获取 SSL 证书
sudo certbot --nginx -d your-domain.com

# 启用站点
sudo ln -s /etc/nginx/sites-available/tg-disk /etc/nginx/sites-enabled/

# 测试并重载 Nginx
sudo nginx -t
sudo systemctl reload nginx
```

## 🔧 获取必需的配置信息

### 获取 Bot Token
1. 在 Telegram 中搜索 `@BotFather`
2. 发送 `/newbot`
3. 按提示设置机器人名称和用户名
4. 复制获得的 Token (格式：`123456789:ABCdefGHIjklMNOpqrsTUVwxyz`)

### 获取 Chat ID
1. 在 Telegram 中搜索 `@userinfobot`
2. 发送任意消息
3. 复制获得的数字 ID

## 📱 配置机器人

### 步骤 7: 添加机器人到聊天
1. 在 Telegram 中搜索你创建的机器人
2. 点击 "Start" 按钮开始对话
3. 发送任意消息给机器人

### 步骤 8: 测试部署
```bash
# 测试本地访问
curl http://localhost:8080

# 测试外网访问 (替换为你的IP或域名)
curl http://your-server-ip:8080
# 或
curl https://your-domain.com
```

访问 `http://your-server-ip:8080` 或 `https://your-domain.com` 应该能看到 tg-disk 的登录界面。

## 📊 监控和优化

### 查看服务状态
```bash
# 查看服务状态
sudo systemctl status tg-disk

# 查看实时日志
sudo journalctl -u tg-disk -f

# 查看系统资源使用
htop
df -h
```

### 性能优化建议
```bash
# 1. 优化系统参数
echo 'vm.swappiness=10' | sudo tee -a /etc/sysctl.conf

# 2. 配置防火墙 (只开放必要端口)
sudo ufw allow ssh
sudo ufw allow 80
sudo ufw allow 443
sudo ufw enable

# 3. 设置定时任务清理临时文件
echo "0 2 * * * find /tmp -name 'upload_*' -type d -mtime +1 -exec rm -rf {} +" | sudo crontab -
```

## 🚨 故障排除

### 常见问题

#### 1. 服务无法启动
```bash
# 检查配置文件
sudo nano /opt/tg-disk/.env

# 检查服务日志
sudo journalctl -u tg-disk --no-pager

# 手动启动测试
cd /opt/tg-disk
sudo ./tg-disk-linux-amd64
```

#### 2. 无法访问网页
```bash
# 检查端口是否开放
sudo netstat -tlnp | grep :8080

# 检查防火墙
sudo ufw status

# 检查 Nginx 配置
sudo nginx -t
sudo systemctl status nginx
```

#### 3. 文件上传失败
```bash
# 检查 Bot Token 和 Chat ID
grep -E "BOT_TOKEN|CHAT_ID" /opt/tg-disk/.env

# 检查网络连接
curl -I https://api.telegram.org

# 查看详细错误日志
sudo journalctl -u tg-disk -f
```

## 📋 部署检查清单

### 部署完成后检查
- [ ] 服务正常运行: `systemctl is-active tg-disk`
- [ ] 网页可以访问: `http://your-ip:8080`
- [ ] 机器人可以响应: 在 Telegram 中测试
- [ ] 文件上传功能正常: 测试上传小文件
- [ ] 大文件分块上传正常: 测试上传 >20MB 文件
- [ ] SSL 证书正常 (如配置): `https://your-domain.com`

### 安全检查
- [ ] 防火墙已配置
- [ ] 使用强密码作为 ACCESS_PWD
- [ ] SSL 证书已配置 (推荐)
- [ ] 定期备份数据
- [ ] 监控服务状态

## 📈 扩展建议

### 当用户增长时
1. **升级配置**: 升级到 2核2GB 配置
2. **添加监控**: 部署 Prometheus + Grafana
3. **负载均衡**: 使用 Nginx 负载均衡
4. **CDN 加速**: 配置 Cloudflare CDN

### 性能监控
```bash
# 安装监控工具 (可选)
./scripts/monitoring-setup.sh

# 或者手动安装基础监控
sudo apt install -y prometheus-node-exporter
sudo systemctl enable prometheus-node-exporter
sudo systemctl start prometheus-node-exporter
```

## 🎉 完成！

部署完成后，你将拥有：
- ✅ 运行在 1核1.5GB VPS 上的 tg-disk 服务
- ✅ 支持无限文件存储 (基于 Telegram)
- ✅ Web 界面和 API 接口
- ✅ 可选的 HTTPS 和域名访问
- ✅ 基本的系统监控

**访问地址**:
- 直接访问: `http://your-server-ip:8080`
- 域名访问: `https://your-domain.com` (如果配置)

**管理命令**:
- 启动服务: `sudo systemctl start tg-disk`
- 停止服务: `sudo systemctl stop tg-disk`
- 重启服务: `sudo systemctl restart tg-disk`
- 查看日志: `sudo journalctl -u tg-disk -f`

现在你可以开始使用 tg-disk 了！🚀