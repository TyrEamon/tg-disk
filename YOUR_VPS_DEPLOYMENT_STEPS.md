# 你的 VPS 部署步骤 (1核1.5GB6GB)

## 🎯 你的配置分析

**VPS 规格**: 1核CPU, 1.5GB内存, 6GB存储  
**适用场景**: 个人使用或小团队 (5-10用户)  
**推荐方案**: VPS 中配版 - 最佳性价比

## 🚀 部署步骤 (三步完成)

### 第一步：连接服务器
```bash
# SSH 连接到你的 VPS
ssh root@your-server-ip

# 更新系统
sudo apt update && sudo apt upgrade -y
```

### 第二步：一键部署 tg-disk
```bash
# 下载快速部署脚本
wget https://raw.githubusercontent.com/Yohann0617/tg-disk/main/scripts/deploy-vps-quick.sh

# 添加执行权限
chmod +x deploy-vps-quick.sh

# 运行自动部署
sudo ./deploy-vps-quick.sh
```

### 第三步：系统优化 (可选但推荐)
```bash
# 下载优化脚本
wget https://raw.githubusercontent.com/Yohann0617/tg-disk/main/scripts/vps-optimizer.sh

# 添加执行权限
chmod +x vps-optimizer.sh

# 运行系统优化
sudo ./vps-optimizer.sh
```

## 📋 部署前准备

### 1. 获取 Telegram Bot Token
1. 在 Telegram 中搜索 `@BotFather`
2. 发送 `/newbot`
3. 按提示设置机器人名称和用户名
4. 复制获得的 Token (格式：`123456789:ABCdefGHIjklMNOpqrsTUVwxyz`)

### 2. 获取 Chat ID
1. 在 Telegram 中搜索 `@userinfobot`
2. 发送任意消息
3. 复制获得的数字 ID

### 3. 准备域名 (可选)
- 如果需要 HTTPS 访问，准备一个域名
- 将域名 A 记录指向你的 VPS IP

## 🔧 部署过程中的配置

### 脚本会询问的配置项：
```
Bot Token: [粘贴你的 Bot Token]
Chat ID: [粘贴你的 Chat ID]
访问密码: [设置一个强密码]
服务端口 (8080): [直接回车使用默认值]
代理地址 (可选): [如不需要代理直接回车]
外部访问 URL (可选): [如无域名直接回车]
```

### Nginx 配置 (可选)：
```
是否配置 Nginx 反向代理和 HTTPS? (y/N): y
请输入域名: your-domain.com
```

## ✅ 部署完成后的验证

### 1. 检查服务状态
```bash
# 检查 tg-disk 服务
sudo systemctl status tg-disk

# 检查 Nginx (如果配置)
sudo systemctl status nginx

# 查看服务日志
sudo journalctl -u tg-disk -f
```

### 2. 访问测试
```bash
# 测试本地访问
curl http://localhost:8080

# 测试外网访问 (替换为你的IP)
curl http://your-server-ip:8080

# 测试域名访问 (如果配置)
curl https://your-domain.com
```

### 3. 功能测试
1. **Web 界面**: 访问 `http://your-ip:8080`
2. **登录验证**: 输入你设置的访问密码
3. **文件上传**: 测试上传小文件 (<20MB)
4. **大文件上传**: 测试上传大文件 (>20MB)
5. **机器人测试**: 在 Telegram 中发送 `get` 获取下载链接

## 🌐 访问地址

部署完成后，你可以通过以下方式访问：

### 直接访问
- **HTTP**: `http://your-server-ip:8080`
- **登录**: 使用你设置的密码

### 域名访问 (如果配置)
- **HTTPS**: `https://your-domain.com`
- **自动重定向**: HTTP 会自动跳转到 HTTPS

### API 接口
- **上传**: `POST http://your-ip:8080/upload`
- **验证**: `POST http://your-ip:8080/verify`
- **下载**: `GET http://your-ip:8080/d?file_id=xxx`

## 📊 资源使用监控

### 查看系统资源
```bash
# 实时监控
htop

# 磁盘使用
df -h

# 内存使用
free -h

# 网络连接
netstat -tlnp
```

### 使用内置监控脚本
```bash
# 运行监控脚本
/opt/monitor.sh

# 查看定时任务
crontab -l
```

## 🔧 常用管理命令

### 服务管理
```bash
# 启动服务
sudo systemctl start tg-disk

# 停止服务
sudo systemctl stop tg-disk

# 重启服务
sudo systemctl restart tg-disk

# 查看状态
sudo systemctl status tg-disk

# 查看日志
sudo journalctl -u tg-disk -f
```

### 配置修改
```bash
# 编辑配置文件
sudo nano /opt/tg-disk/.env

# 重启服务使配置生效
sudo systemctl restart tg-disk
```

### 系统维护
```bash
# 手动清理系统
/opt/cleanup.sh

# 手动备份
/opt/backup.sh

# 手动性能调优
/opt/performance-tune.sh
```

## 🚨 故障排除

### 服务无法启动
```bash
# 检查配置文件
sudo nano /opt/tg-disk/.env

# 手动启动测试
cd /opt/tg-disk
sudo ./tg-disk-linux-amd64

# 查看详细日志
sudo journalctl -u tg-disk --no-pager
```

### 无法访问网页
```bash
# 检查端口
sudo netstat -tlnp | grep :8080

# 检查防火墙
sudo ufw status

# 检查 Nginx (如果使用)
sudo nginx -t
sudo systemctl status nginx
```

### 文件上传失败
```bash
# 检查 Bot Token 和 Chat ID
grep -E "BOT_TOKEN|CHAT_ID" /opt/tg-disk/.env

# 测试 Telegram API 连接
curl -I https://api.telegram.org

# 查看详细错误日志
sudo journalctl -u tg-disk -f
```

## 📈 性能优化建议

### 针对 1.5GB 内存的优化
1. **内存监控**: 定期检查内存使用率
2. **缓存清理**: 系统会自动清理内存缓存
3. **进程限制**: 已配置合适的进程限制
4. **swap 优化**: 已设置 swappiness=10

### 网络优化
1. **连接优化**: 已配置 TCP 参数优化
2. **文件描述符**: 已增加文件描述符限制
3. **反向代理**: Nginx 提供更好的并发处理

### 存储优化
1. **日志轮转**: 已配置自动日志清理
2. **临时文件**: 已配置自动清理临时文件
3. **磁盘监控**: 系统会监控磁盘使用率

## 🔒 安全建议

### 基础安全
- ✅ 已配置防火墙
- ✅ 已优化 SSH 安全配置
- ✅ 已禁用 root 密码登录
- ✅ 已配置 SSL 证书 (如果使用域名)

### 额外安全措施
```bash
# 定期更新系统
sudo apt update && sudo apt upgrade -y

# 检查登录日志
sudo last -n 20

# 监控异常登录
sudo grep "Failed password" /var/log/auth.log
```

## 📋 部署检查清单

### 部署完成后检查
- [ ] tg-disk 服务正常运行
- [ ] 网页可以正常访问
- [ ] 机器人可以响应消息
- [ ] 小文件上传功能正常
- [ ] 大文件分块上传功能正常
- [ ] SSL 证书正常 (如果配置)
- [ ] 防火墙配置正确
- [ ] 监控脚本正常工作
- [ ] 备份脚本正常工作
- [ ] 自动清理脚本正常工作

### 性能检查
- [ ] CPU 使用率 < 80%
- [ ] 内存使用率 < 80%
- [ ] 磁盘使用率 < 80%
- [ ] 网络连接正常
- [ ] 响应时间合理

## 🎉 完成！

恭喜！你的 tg-disk 服务已经成功部署在 1核1.5GB6GB 的 VPS 上。

### 你现在拥有：
✅ **无限文件存储** - 基于 Telegram 云存储  
✅ **Web 界面** - 支持拖拽上传  
✅ **API 接口** - 支持程序调用  
✅ **安全访问** - 密码保护 + HTTPS  
✅ **自动监控** - 系统资源监控  
✅ **自动备份** - 配置文件自动备份  
✅ **自动清理** - 日志和临时文件自动清理  

### 访问方式：
- **直接访问**: `http://your-ip:8080`
- **域名访问**: `https://your-domain.com` (如果配置)

### 管理工具：
- **系统监控**: `/opt/monitor.sh`
- **手动备份**: `/opt/backup.sh`
- **系统清理**: `/opt/cleanup.sh`

现在你可以开始使用 tg-disk 了！🚀

---

**需要帮助？**
- 查看完整文档: `DEPLOYMENT.md`
- 问题反馈: GitHub Issues
- 技术支持: 项目社区