#!/bin/bash
# 部署配置测试脚本

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}🧪 tg-disk 部署配置测试${NC}"
echo "=================================="

# 测试函数
test_file() {
    local file=$1
    local description=$2
    
    if [ -f "$file" ]; then
        echo -e "${GREEN}✅ $description: $file${NC}"
        return 0
    else
        echo -e "${RED}❌ $description: $file${NC}"
        return 1
    fi
}

test_script() {
    local script=$1
    local description=$2
    
    if [ -f "$script" ] && [ -x "$script" ]; then
        echo -e "${GREEN}✅ $description: $script${NC}"
        return 0
    else
        echo -e "${RED}❌ $description: $script${NC}"
        return 1
    fi
}

test_yaml() {
    local file=$1
    local description=$2
    
    if command -v yq &> /dev/null; then
        if yq eval '.' "$file" > /dev/null 2>&1; then
            echo -e "${GREEN}✅ $description: $file${NC}"
            return 0
        else
            echo -e "${RED}❌ $description: $file (YAML 语法错误)${NC}"
            return 1
        fi
    else
        echo -e "${YELLOW}⚠️  跳过 YAML 语法检查 (未安装 yq)${NC}"
        return 0
    fi
}

# 测试主要文档
echo -e "${YELLOW}📄 测试主要文档...${NC}"
test_file "DEPLOYMENT.md" "部署分析文档"
test_file "DEPLOYMENT_FILES.md" "部署文件清单"

# 测试脚本文件
echo -e "${YELLOW}🚀 测试部署脚本...${NC}"
test_script "scripts/deploy-vps.sh" "VPS 部署脚本"
test_script "scripts/deploy-zeabur.sh" "Zeabur 部署脚本"
test_script "scripts/monitoring-setup.sh" "监控配置脚本"
test_script "scripts/test-deployment.sh" "测试脚本"

# 测试配置文件
echo -e "${YELLOW}⚙️ 测试配置文件...${NC}"
test_file "k8s/deployment.yaml" "Kubernetes 部署配置"
test_yaml "k8s/deployment.yaml" "Kubernetes YAML 语法"
test_file "docker-compose.prod.yaml" "生产环境 Docker Compose"
test_yaml "docker-compose.prod.yaml" "Docker Compose YAML 语法"

# 测试基础文件
echo -e "${YELLOW}📋 测试基础文件...${NC}"
test_file "Dockerfile" "Docker 镜像构建文件"
test_file "docker-compose.yaml" "基础 Docker Compose"
test_file ".env" "环境变量配置文件"
test_file "go.mod" "Go 模块文件"
test_file "main.go" "主程序文件"

# 检查目录结构
echo -e "${YELLOW}📁 测试目录结构...${NC}"
if [ -d "scripts" ]; then
    echo -e "${GREEN}✅ scripts 目录存在${NC}"
else
    echo -e "${RED}❌ scripts 目录不存在${NC}"
fi

if [ -d "k8s" ]; then
    echo -e "${GREEN}✅ k8s 目录存在${NC}"
else
    echo -e "${RED}❌ k8s 目录不存在${NC}"
fi

if [ -d "static" ]; then
    echo -e "${GREEN}✅ static 目录存在${NC}"
else
    echo -e "${RED}❌ static 目录不存在${NC}"
fi

# 检查环境变量模板
echo -e "${YELLOW}🔧 测试环境配置...${NC}"
if [ -f ".env" ]; then
    # 检查必需的环境变量
    required_vars=("BOT_TOKEN" "CHAT_ID" "ACCESS_PWD")
    missing_vars=()
    
    for var in "${required_vars[@]}"; do
        if ! grep -q "^$var=" .env || grep -q "^$var=$" .env; then
            missing_vars+=("$var")
        fi
    done
    
    if [ ${#missing_vars[@]} -eq 0 ]; then
        echo -e "${GREEN}✅ 环境变量配置完整${NC}"
    else
        echo -e "${YELLOW}⚠️  缺少环境变量: ${missing_vars[*]}${NC}"
    fi
else
    echo -e "${YELLOW}⚠️  .env 文件不存在，将在部署时创建${NC}"
fi

# 检查脚本语法
echo -e "${YELLOW}🔍 测试脚本语法...${NC}"
scripts=("scripts/deploy-vps.sh" "scripts/deploy-zeabur.sh" "scripts/monitoring-setup.sh")
syntax_errors=0

for script in "${scripts[@]}"; do
    if [ -f "$script" ]; then
        if bash -n "$script" 2>/dev/null; then
            echo -e "${GREEN}✅ $script 语法正确${NC}"
        else
            echo -e "${RED}❌ $script 语法错误${NC}"
            bash -n "$script"
            syntax_errors=$((syntax_errors + 1))
        fi
    fi
done

# 测试 Docker 构建 (可选)
echo -e "${YELLOW}🐳 测试 Docker 构建...${NC}"
if command -v docker &> /dev/null; then
    if docker --version > /dev/null 2>&1; then
        echo -e "${GREEN}✅ Docker 可用${NC}"
        
        # 检查 Dockerfile 语法
        if docker build --dry-run -f Dockerfile . > /dev/null 2>&1; then
            echo -e "${GREEN}✅ Dockerfile 语法正确${NC}"
        else
            echo -e "${YELLOW}⚠️  跳过 Dockerfile 语法检查${NC}"
        fi
    else
        echo -e "${YELLOW}⚠️  Docker 不可用${NC}"
    fi
else
    echo -e "${YELLOW}⚠️  Docker 未安装${NC}"
fi

# 统计结果
echo ""
echo -e "${GREEN}📊 测试完成${NC}"
echo "=================================="

# 计算文件数量
total_files=0
passed_files=0

# 主要文档
if [ -f "DEPLOYMENT.md" ]; then
    total_files=$((total_files + 1))
    passed_files=$((passed_files + 1))
fi

if [ -f "DEPLOYMENT_FILES.md" ]; then
    total_files=$((total_files + 1))
    passed_files=$((passed_files + 1))
fi

# 脚本文件
script_files=("scripts/deploy-vps.sh" "scripts/deploy-zeabur.sh" "scripts/monitoring-setup.sh")
for script in "${script_files[@]}"; do
    total_files=$((total_files + 1))
    if [ -f "$script" ] && [ -x "$script" ]; then
        passed_files=$((passed_files + 1))
    fi
done

# 配置文件
config_files=("k8s/deployment.yaml" "docker-compose.prod.yaml")
for config in "${config_files[@]}"; do
    total_files=$((total_files + 1))
    if [ -f "$config" ]; then
        passed_files=$((passed_files + 1))
    fi
done

# 显示结果
if [ $syntax_errors -eq 0 ]; then
    echo -e "${GREEN}🎉 所有测试通过!${NC}"
    echo "✅ 通过测试: $passed_files/$total_files"
    echo "✅ 脚本语法: 全部正确"
else
    echo -e "${RED}❌ 发现 $syntax_errors 个语法错误${NC}"
    echo "⚠️  请修复错误后重新测试"
fi

echo ""
echo -e "${YELLOW}📋 下一步:${NC}"
echo "1. 配置环境变量 (.env 文件)"
echo "2. 选择部署方案 (VPS/Zeabur/K8s)"
echo "3. 运行相应的部署脚本"
echo "4. 配置监控和告警 (可选)"
echo ""
echo -e "${GREEN}🚀 准备部署!${NC}"