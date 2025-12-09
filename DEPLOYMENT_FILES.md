# tg-disk 部署文件清单

本文档列出了为 tg-disk 项目创建的所有部署相关文件。

## 📁 文件结构

```
/home/engine/project/
├── DEPLOYMENT.md                    # 主要部署分析文档
├── DEPLOYMENT_FILES.md              # 本文件 - 部署文件清单
├── scripts/
│   ├── deploy-vps.sh               # VPS 一键部署脚本
│   ├── deploy-zeabur.sh            # Zeabur 一键部署脚本
│   └── monitoring-setup.sh         # 监控系统配置脚本
├── k8s/
│   └── deployment.yaml              # Kubernetes 部署配置
├── docker-compose.prod.yaml        # 生产环境 Docker Compose
└── monitoring/                      # 监控配置目录 (由脚本创建)
    ├── docker-compose.monitoring.yml
    ├── prometheus/
    ├── grafana/
    └── alertmanager/
```

## 📄 文件详细说明

### 📖 主要文档

#### `DEPLOYMENT.md`
- **用途**: 完整的部署分析报告
- **内容**: 
  - 项目架构深度解析
  - 资源需求评估
  - 多平台部署方案对比
  - 推荐部署方案
  - 详细部署指南
  - 性能优化建议
  - 成本对比分析

#### `DEPLOYMENT_FILES.md`
- **用途**: 本文件，部署文件清单和说明

### 🚀 部署脚本

#### `scripts/deploy-vps.sh`
- **用途**: VPS 一键部署脚本
- **支持系统**: Ubuntu 20.04+, Debian 10+, CentOS 8+
- **功能**:
  - 自动安装依赖
  - 创建系统用户和目录
  - 下载和配置应用
  - 创建 systemd 服务
  - 配置 Nginx 反向代理和 SSL
  - 设置防火墙和安全配置

**使用方法**:
```bash
sudo chmod +x scripts/deploy-vps.sh
sudo ./scripts/deploy-vps.sh
```

#### `scripts/deploy-zeabur.sh`
- **用途**: Zeabur 平台部署准备脚本
- **功能**:
  - 创建 Zeabur 配置文件
  - 生成环境变量模板
  - Fork 仓库到 GitHub
  - 创建部署指南

**使用方法**:
```bash
chmod +x scripts/deploy-zeabur.sh
./scripts/deploy-zeabur.sh
```

#### `scripts/monitoring-setup.sh`
- **用途**: 监控系统配置脚本
- **功能**:
  - 配置 Prometheus 监控
  - 设置 Grafana 仪表板
  - 配置 AlertManager 告警
  - 创建监控 Docker Compose

**使用方法**:
```bash
chmod +x scripts/monitoring-setup.sh
./scripts/monitoring-setup.sh
```

### ☸️ Kubernetes 配置

#### `k8s/deployment.yaml`
- **用途**: Kubernetes 完整部署配置
- **包含资源**:
  - Secret (敏感信息)
  - ConfigMap (配置信息)
  - Deployment (应用部署)
  - Service (服务暴露)
  - Ingress (外部访问)
  - HPA (自动扩缩容)
  - ServiceMonitor (Prometheus 监控)
  - NetworkPolicy (网络安全)

**适用平台**: Leaflow, GKE, EKS, AKS 等所有 Kubernetes 平台

### 🐳 Docker 配置

#### `docker-compose.prod.yaml`
- **用途**: 生产环境 Docker Compose 配置
- **包含服务**:
  - tg-disk 主服务
  - Redis 缓存 (可选)
  - Nginx 反向代理
  - Prometheus 监控 (可选)
  - Grafana 可视化 (可选)

**特性**:
  - 安全配置 (no-new-privileges, read-only)
  - 资源限制
  - 健康检查
  - 日志管理
  - 网络隔离

## 🎯 快速开始指南

### 1. 个人用户 (Zeabur 部署)
```bash
# 1. 准备 Zeabur 部署
./scripts/deploy-zeabur.sh

# 2. 编辑 .env 文件配置参数
cp .env.example .env
nano .env

# 3. Fork 仓库到 GitHub
# 4. 在 Zeabur 控制台创建项目并配置环境变量
```

### 2. VPS 部署
```bash
# 1. 一键部署到 VPS
sudo ./scripts/deploy-vps.sh

# 2. 配置环境变量
sudo nano /opt/tg-disk/.env

# 3. 重启服务
sudo systemctl restart tg-disk
```

### 3. Kubernetes 部署
```bash
# 1. 创建 Secret
kubectl create secret generic tg-disk-secrets \
  --from-literal=bot-token="your_bot_token" \
  --from-literal=chat-id="your_chat_id" \
  --from-literal=access-pwd="your_password"

# 2. 部署应用
kubectl apply -f k8s/deployment.yaml

# 3. 检查状态
kubectl get pods -l app=tg-disk
```

### 4. 生产环境 (Docker Compose)
```bash
# 1. 配置环境变量
cp .env.example .env
nano .env

# 2. 启动服务
docker-compose -f docker-compose.prod.yaml up -d

# 3. 配置监控 (可选)
./scripts/monitoring-setup.sh
cd monitoring
./start-monitoring.sh
```

## 🔧 配置要求

### 必需配置
- `BOT_TOKEN`: Telegram Bot Token
- `CHAT_ID`: Telegram Chat ID  
- `ACCESS_PWD`: 访问密码

### 可选配置
- `PORT`: 服务端口 (默认: 8080)
- `PROXY`: HTTP 代理地址
- `BASE_URL`: 外部访问 URL

### 获取 Bot Token 和 Chat ID
1. **Bot Token**: 与 @BotFather 对话，发送 `/newbot`
2. **Chat ID**: 与 @userinfobot 对话，发送任意消息

## 📊 监控配置

### 启用完整监控
```bash
# 1. 设置监控系统
./scripts/monitoring-setup.sh

# 2. 启动监控服务
cd monitoring
./start-monitoring.sh

# 3. 访问监控界面
# Prometheus: http://localhost:9090
# Grafana: http://localhost:3000 (admin/admin123)
```

### 监控指标
- 服务可用性
- CPU 和内存使用率
- 上传/下载请求数
- 错误率和响应时间
- 系统资源使用情况

## 🛡️ 安全配置

### 网络安全
- 使用反向代理 (Nginx)
- 启用 HTTPS/TLS
- 配置防火墙规则
- 限制端口访问

### 应用安全
- 非 root 用户运行
- 只读文件系统
- 资源限制
- 安全上下文配置

### 数据安全
- 敏感信息使用 Secret
- 定期备份配置
- 访问日志记录
- 告警通知配置

## 🚨 故障排除

### 常见问题
1. **服务无法启动**: 检查环境变量配置
2. **上传失败**: 验证 Bot Token 和 Chat ID
3. **访问被拒绝**: 确认防火墙和代理配置
4. **内存不足**: 调整资源限制

### 日志查看
```bash
# systemd 服务
journalctl -u tg-disk -f

# Docker 容器
docker logs -f tg-disk

# Kubernetes Pod
kubectl logs -f deployment/tg-disk
```

## 📞 技术支持

### 文档资源
- [主部署文档](DEPLOYMENT.md)
- [项目 README](README.md)
- [GitHub Issues](https://github.com/Yohann0617/tg-disk/issues)

### 社区支持
- GitHub Discussions
- Telegram 群组
- 技术博客和教程

---

*最后更新: 2024年12月*  
*版本: v1.0*