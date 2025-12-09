#!/bin/bash
# Zeabur 一键部署脚本 for tg-disk

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}🚀 tg-disk Zeabur 一键部署脚本${NC}"
echo "=================================="

# 检查依赖
check_dependencies() {
    echo -e "${YELLOW}📋 检查依赖...${NC}"
    
    if ! command -v git &> /dev/null; then
        echo -e "${RED}错误: 未安装 git${NC}"
        exit 1
    fi
    
    if ! command -v gh &> /dev/null; then
        echo -e "${YELLOW}⚠️  未安装 GitHub CLI，将使用手动方式${NC}"
    fi
}

# 创建 Zeabur 配置
create_zeabur_config() {
    echo -e "${YELLOW}⚙️ 创建 Zeabur 配置...${NC}"
    
    # 创建 zeabur.yaml
    cat > zeabur.yaml << 'EOF'
name: tg-disk
type: docker
dockerfile: Dockerfile
ports:
  - port: 8080
    protocol: HTTP
env:
  - key: PORT
    value: "8080"
EOF

    # 创建 Dockerfile (如果不存在)
    if [ ! -f "Dockerfile" ]; then
        cat > Dockerfile << 'EOF'
FROM golang:1.21-alpine AS builder

WORKDIR /app

COPY . .

RUN go build -o app .

FROM alpine:latest

RUN apk add --no-cache ca-certificates openssl tzdata && \
        ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime \
        && echo "Asia/Shanghai" > /etc/timezone \
        && apk del

WORKDIR /app

COPY --from=builder /app/app .

EXPOSE 8080

CMD ["./app"]
EOF
    fi

    echo -e "${GREEN}✅ Zeabur 配置文件创建完成${NC}"
}

# 创建环境变量模板
create_env_template() {
    echo -e "${YELLOW}📝 创建环境变量模板...${NC}"
    
    cat > .env.example << 'EOF'
# tg-disk 环境变量配置
# 复制此文件为 .env 并填入实际值

# 必需配置
BOT_TOKEN=your_bot_token_here
CHAT_ID=your_chat_id_here
ACCESS_PWD=your_secure_password

# 可选配置
PORT=8080
PROXY=
BASE_URL=
EOF

    echo -e "${GREEN}✅ 环境变量模板创建完成${NC}"
    echo -e "${YELLOW}请编辑 .env 文件配置你的参数${NC}"
}

# Fork 仓库到 GitHub
fork_repository() {
    echo -e "${YELLOW}🔀 Fork 仓库...${NC}"
    
    # 检查是否已经是 git 仓库
    if [ ! -d ".git" ]; then
        echo -e "${YELLOW}初始化 Git 仓库...${NC}"
        git init
        git add .
        git commit -m "Initial commit: Add tg-disk source code"
    fi
    
    # 检查远程仓库
    if ! git remote get-url origin &> /dev/null; then
        echo -e "${YELLOW}请手动执行以下步骤:${NC}"
        echo "1. 访问 https://github.com/Yohann0617/tg-disk"
        echo "2. 点击 'Fork' 按钮将仓库 fork 到你的账号"
        echo "3. 添加你的 fork 作为远程仓库:"
        echo "   git remote add origin https://github.com/YOUR_USERNAME/tg-disk.git"
        echo "4. 推送代码:"
        echo "   git push -u origin main"
        echo ""
        echo -e "${GREEN}或者使用 GitHub CLI 自动完成 (需要先登录):${NC}"
        echo "gh repo fork Yohann0617/tg-disk --clone=false"
        echo "git remote add origin https://github.com/YOUR_USERNAME/tg-disk.git"
        echo "git push -u origin main"
    else
        echo -e "${GREEN}✅ 远程仓库已配置${NC}"
    fi
}

# 创建 Zeabur 部署说明
create_deployment_guide() {
    cat > ZEABUR_DEPLOY.md << 'EOF'
# Zeabur 部署指南

## 1. 准备工作

1. 注册 [Zeabur](https://zeabur.com) 账号
2. Fork tg-disk 仓库到你的 GitHub 账号
3. 在 Zeabur 中连接你的 GitHub 账号

## 2. 创建项目

1. 登录 Zeabur 控制台
2. 点击 "New Project"
3. 选择 "Deploy from Git"
4. 选择你 fork 的 tg-disk 仓库
5. 选择 "Docker" 部署方式

## 3. 配置环境变量

在 Zeabur 控制台中设置以下环境变量：

```bash
# 必需配置
BOT_TOKEN=your_bot_token_here
CHAT_ID=your_chat_id_here
ACCESS_PWD=your_secure_password

# 可选配置
PORT=8080
PROXY=
BASE_URL=https://your-project.zeabur.app
```

### 获取 Bot Token 和 Chat ID

1. **Bot Token**:
   - 与 @BotFather 对话
   - 发送 `/newbot` 创建新机器人
   - 获取 Token

2. **Chat ID**:
   - 与 @userinfobot 对话
   - 发送任意消息获取数字 ID

## 4. 部署

1. 点击 "Deploy" 开始部署
2. 等待部署完成 (通常 1-2 分钟)
3. 部署完成后会获得访问 URL

## 5. 访问应用

部署完成后，你可以通过以下方式访问：

- Web 界面: `https://your-project.zeabur.app`
- API 上传: `https://your-project.zeabur.app/upload`

## 6. 常见问题

### Q: 部署失败怎么办？
A: 检查环境变量配置，特别是 BOT_TOKEN 和 CHAT_ID

### Q: 如何自定义域名？
A: 在 Zeabur 控制台的域名设置中添加自定义域名

### Q: 如何查看日志？
A: 在 Zeabur 控制台的项目页面查看实时日志

### Q: 免费版有什么限制？
A: 免费版提供 512MB RAM，10GB 存储，100GB 流量/月

## 7. 高级配置

### 启用 HTTPS
Zeabur 自动为所有项目提供 HTTPS 证书

### 设置自定义域名
1. 在 Zeabur 控制台添加域名
2. 配置 DNS 记录指向 Zeabur
3. 等待证书自动签发

### 监控和告警
Zeabur 提供内置的监控和告警功能，可以在控制台查看资源使用情况
EOF

    echo -e "${GREEN}✅ Zeabur 部署指南创建完成: ZEABUR_DEPLOY.md${NC}"
}

# 显示后续步骤
show_next_steps() {
    echo -e "${GREEN}🎉 准备工作完成!${NC}"
    echo ""
    echo -e "${YELLOW}📋 后续步骤:${NC}"
    echo "1. 编辑 .env 文件配置你的参数"
    echo "2. Fork 仓库到你的 GitHub 账号"
    echo "3. 在 Zeabur 中创建项目并连接 GitHub"
    echo "4. 配置环境变量"
    echo "5. 部署应用"
    echo ""
    echo -e "${YELLOW}📖 详细指南请查看: ZEABUR_DEPLOY.md${NC}"
    echo ""
    echo -e "${GREEN}🚀 开始部署吧!${NC}"
}

# 主函数
main() {
    check_dependencies
    create_zeabur_config
    create_env_template
    create_deployment_guide
    fork_repository
    show_next_steps
}

# 执行主函数
main "$@"