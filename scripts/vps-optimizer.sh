#!/bin/bash
# VPS 优化脚本 - 针对 1核1.5GB6GB 配置

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${GREEN}🔧 VPS 优化脚本${NC}"
echo -e "${BLUE}针对 1核1.5GB6GB 配置优化${NC}"
echo "=================================="

# 检查是否为 root
if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}错误: 此脚本需要 root 权限运行${NC}"
    echo "请使用: sudo $0"
    exit 1
fi

# 系统信息
show_system_info() {
    echo -e "${YELLOW}📊 当前系统信息:${NC}"
    echo "  - CPU 核心数: $(nproc)"
    echo "  - 内存总量: $(free -h | awk '/^Mem:/{print $2}')"
    echo "  - 可用内存: $(free -h | awk '/^Mem:/{print $7}')"
    echo "  - 磁盘使用: $(df -h / | awk 'NR==2{print $3"/"$2" ("$5")"}')"
    echo "  - 系统负载: $(uptime | awk -F'load average:' '{print $2}')"
    echo "  - 运行时间: $(uptime -p)"
    echo ""
}

# 系统更新
update_system() {
    echo -e "${YELLOW}🔄 更新系统...${NC}"
    apt update
    apt upgrade -y
    apt autoremove -y
    apt autoclean
    echo -e "${GREEN}✅ 系统更新完成${NC}"
    echo ""
}

# 内核参数优化
optimize_kernel() {
    echo -e "${YELLOW}⚙️ 优化内核参数...${NC}"
    
    # 创建优化配置
    cat >> /etc/sysctl.conf << 'EOF'

# tg-disk VPS 优化配置
# 内存优化
vm.swappiness=10
vm.dirty_ratio=15
vm.dirty_background_ratio=5

# 网络优化
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.ipv4.tcp_rmem=4096 87380 16777216
net.ipv4.tcp_wmem=4096 65536 16777216
net.core.netdev_max_backlog=5000

# 文件描述符限制
fs.file-max=65536

# 进程限制
kernel.pid_max=4194303
EOF
    
    # 应用配置
    sysctl -p
    
    echo -e "${GREEN}✅ 内核参数优化完成${NC}"
    echo ""
}

# 限制配置优化
optimize_limits() {
    echo -e "${YELLOW}📝 优化系统限制...${NC}"
    
    # 创建 limits 配置
    cat > /etc/security/limits.d/99-tg-disk.conf << 'EOF'
# tg-disk 优化配置
* soft nofile 65536
* hard nofile 65536
* soft nproc 32768
* hard nproc 32768
root soft nofile 65536
root hard nofile 65536
root soft nproc 32768
root hard nproc 32768
EOF
    
    echo -e "${GREEN}✅ 系统限制优化完成${NC}"
    echo ""
}

# SSH 安全配置
secure_ssh() {
    echo -e "${YELLOW}🔒 SSH 安全配置...${NC}"
    
    # 备份原配置
    cp /etc/ssh/sshd_config /etc/ssh/sshd_config.backup
    
    # 修改 SSH 配置
    sed -i 's/#Port 22/Port 22/' /etc/ssh/sshd_config
    sed -i 's/#PermitRootLogin yes/PermitRootLogin prohibit-password/' /etc/ssh/sshd_config
    sed -i 's/#PasswordAuthentication yes/PasswordAuthentication no/' /etc/ssh/sshd_config
    sed -i 's/#MaxAuthTries 6/MaxAuthTries 3/' /etc/ssh/sshd_config
    sed -i 's/#ClientAliveInterval 0/ClientAliveInterval 300/' /etc/ssh/sshd_config
    sed -i 's/#ClientAliveCountMax 3/ClientAliveCountMax 2/' /etc/ssh/sshd_config
    
    # 重启 SSH 服务
    systemctl restart sshd
    
    echo -e "${GREEN}✅ SSH 安全配置完成${NC}"
    echo "  - 禁用 root 密码登录"
    echo "  - 限制认证尝试次数"
    echo "  - 启用会话超时"
    echo "  ⚠️  请确保已配置 SSH 密钥"
    echo ""
}

# 防火墙配置
setup_firewall() {
    echo -e "${YELLOW}🔥 配置防火墙...${NC}"
    
    # 重置防火墙
    ufw --force reset
    
    # 默认策略
    ufw default deny incoming
    ufw default allow outgoing
    
    # 允许 SSH
    ufw allow ssh
    
    # 允许 HTTP/HTTPS
    ufw allow 80/tcp
    ufw allow 443/tcp
    
    # 启用防火墙
    ufw --force enable
    
    echo -e "${GREEN}✅ 防火墙配置完成${NC}"
    echo "  - SSH: 允许"
    echo "  - HTTP(80): 允许"
    echo "  - HTTPS(443): 允许"
    echo "  - 其他端口: 拒绝"
    echo ""
}

# 安装监控工具
install_monitoring() {
    echo -e "${YELLOW}📊 安装监控工具...${NC}"
    
    # 安装基础监控工具
    apt install -y htop iotop nethogs
    
    # 安装 Node Exporter
    if ! command -v prometheus-node-exporter &> /dev/null; then
        apt install -y prometheus-node-exporter
        systemctl enable prometheus-node-exporter
        systemctl start prometheus-node-exporter
        echo -e "${GREEN}✅ Prometheus Node Exporter 已安装 (端口: 9100)${NC}"
    else
        echo -e "${YELLOW}⚠️  Prometheus Node Exporter 已安装${NC}"
    fi
    
    # 安装日志管理工具
    apt install -y logrotate
    
    echo -e "${GREEN}✅ 监控工具安装完成${NC}"
    echo ""
}

# 配置自动清理
setup_cleanup() {
    echo -e "${YELLOW}🧹 配置自动清理...${NC}"
    
    # 创建清理脚本
    cat > /opt/cleanup.sh << 'EOF'
#!/bin/bash
# 系统清理脚本

# 清理包缓存
apt autoremove -y
apt autoclean

# 清理临时文件
find /tmp -type f -atime +7 -delete
find /var/tmp -type f -atime +7 -delete

# 清理日志文件 (保留最近7天)
find /var/log -name "*.log" -type f -mtime +7 -exec truncate -s 0 {} \;
find /var/log -name "*.log.*" -type f -mtime +7 -delete

# 清理 tg-disk 临时文件
find /tmp -name "upload_*" -type d -mtime +1 -exec rm -rf {} \; 2>/dev/null || true

# 清理 Docker (如果安装)
if command -v docker &> /dev/null; then
    docker system prune -f
fi

echo "系统清理完成: $(date)"
EOF
    
    chmod +x /opt/cleanup.sh
    
    # 添加到定时任务
    (crontab -l 2>/dev/null; echo "0 2 * * * /opt/cleanup.sh >> /var/log/cleanup.log 2>&1") | crontab -
    
    echo -e "${GREEN}✅ 自动清理配置完成${NC}"
    echo "  - 每天凌晨2点自动执行"
    echo "  - 清理日志: /var/log/cleanup.log"
    echo ""
}

# 配置日志轮转
setup_logrotate() {
    echo -e "${YELLOW}📋 配置日志轮转...${NC}"
    
    # 创建 tg-disk 日志轮转配置
    cat > /etc/logrotate.d/tg-disk << 'EOF'
/opt/tg-disk/logs/*.log {
    daily
    missingok
    rotate 7
    compress
    delaycompress
    notifempty
    create 644 root root
    postrotate
        systemctl reload tg-disk || true
    endscript
}
EOF
    
    # 创建系统日志轮转配置
    cat > /etc/logrotate.d/system-cleanup << 'EOF'
/var/log/*.log {
    weekly
    missingok
    rotate 4
    compress
    delaycompress
    notifempty
    sharedscripts
    postrotate
        systemctl reload rsyslog || true
    endscript
}
EOF
    
    echo -e "${GREEN}✅ 日志轮转配置完成${NC}"
    echo ""
}

# 性能调优
performance_tuning() {
    echo -e "${YELLOW}⚡ 性能调优...${NC}"
    
    # 创建性能调优脚本
    cat > /opt/performance-tune.sh << 'EOF'
#!/bin/bash
# 性能调优脚本

# 清理内存缓存
sync && echo 3 > /proc/sys/vm/drop_caches

# 优化进程调度
echo 'deadline' > /sys/block/sda/queue/scheduler 2>/dev/null || true

# 设置 CPU 调度器
echo 'powersave' > /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || true

echo "性能调优完成: $(date)"
EOF
    
    chmod +x /opt/performance-tune.sh
    
    # 添加到定时任务 (每周执行)
    (crontab -l 2>/dev/null; echo "0 3 * * 0 /opt/performance-tune.sh >> /var/log/performance-tune.log 2>&1") | crontab -
    
    echo -e "${GREEN}✅ 性能调优配置完成${NC}"
    echo "  - 每周日凌晨3点自动执行"
    echo "  - 清理内存缓存"
    echo "  - 优化进程调度"
    echo ""
}

# 创建监控脚本
create_monitoring_script() {
    echo -e "${YELLOW}📈 创建监控脚本...${NC}"
    
    cat > /opt/monitor.sh << 'EOF'
#!/bin/bash
# 系统监控脚本

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${GREEN}📊 系统监控报告${NC}"
echo "=================="

# 基础信息
echo -e "${YELLOW}系统信息:${NC}"
echo "  - 时间: $(date)"
echo "  - 运行时间: $(uptime -p)"
echo "  - 负载: $(uptime | awk -F'load average:' '{print $2}')"

# CPU 使用率
CPU_USAGE=$(top -bn1 | grep "Cpu(s)" | awk '{print $2}' | sed 's/%us,//')
echo -e "${YELLOW}CPU 使用率:${NC} ${CPU_USAGE}%"

# 内存使用
MEMORY_INFO=$(free -h | grep '^Mem:')
TOTAL_MEM=$(echo $MEMORY_INFO | awk '{print $2}')
USED_MEM=$(echo $MEMORY_INFO | awk '{print $3}')
AVAIL_MEM=$(echo $MEMORY_INFO | awk '{print $7}')
echo -e "${YELLOW}内存使用:${NC} ${USED_MEM}/${TOTAL_MEM} (可用: ${AVAIL_MEM})"

# 磁盘使用
DISK_USAGE=$(df -h / | awk 'NR==2{print $3"/"$2" ("$5")"}')
echo -e "${YELLOW}磁盘使用:${NC} ${DISK_USAGE}"

# 网络连接
TCP_CONNECTIONS=$(netstat -an | grep ':80\|:443\|:8080' | grep ESTABLISHED | wc -l)
echo -e "${YELLOW}活跃连接:${NC} ${TCP_CONNECTIONS}"

# tg-disk 服务状态
if systemctl is-active --quiet tg-disk; then
    echo -e "${GREEN}tg-disk 服务: 运行中${NC}"
else
    echo -e "${RED}tg-disk 服务: 已停止${NC}"
fi

# Nginx 服务状态
if systemctl is-active --quiet nginx; then
    echo -e "${GREEN}Nginx 服务: 运行中${NC}"
else
    echo -e "${RED}Nginx 服务: 已停止${NC}"
fi

# Node Exporter 状态
if systemctl is-active --quiet prometheus-node-exporter; then
    echo -e "${GREEN}监控服务: 运行中 (端口: 9100)${NC}"
else
    echo -e "${RED}监控服务: 已停止${NC}"
fi

echo "=================="

# 警告检查
MEMORY_USAGE=$(free | grep '^Mem:' | awk '{printf("%.1f"), $3/$2 * 100.0}')
DISK_USAGE=$(df / | awk 'NR==2{print $5}' | sed 's/%//')

if (( $(echo "$MEMORY_USAGE > 80" | bc -l) )); then
    echo -e "${RED}⚠️  内存使用率过高: ${MEMORY_USAGE}%${NC}"
fi

if [ "$DISK_USAGE" -gt 80 ]; then
    echo -e "${RED}⚠️  磁盘使用率过高: ${DISK_USAGE}%${NC}"
fi

echo ""
EOF
    
    chmod +x /opt/monitor.sh
    
    echo -e "${GREEN}✅ 监控脚本创建完成${NC}"
    echo "  - 运行命令: /opt/monitor.sh"
    echo ""
}

# 创建备份脚本
create_backup_script() {
    echo -e "${YELLOW}💾 创建备份脚本...${NC}"
    
    cat > /opt/backup.sh << 'EOF'
#!/bin/bash
# 备份脚本

BACKUP_DIR="/opt/backups"
DATE=$(date +%Y%m%d-%H%M%S)
BACKUP_FILE="$BACKUP_DIR/tg-disk-backup-$DATE.tar.gz"

# 创建备份目录
mkdir -p $BACKUP_DIR

# 备份 tg-disk 配置
if [ -d "/opt/tg-disk" ]; then
    tar -czf $BACKUP_FILE -C /opt tg-disk/.env tg-disk/logs 2>/dev/null || true
    echo "备份完成: $BACKUP_FILE"
    
    # 保留最近7天的备份
    find $BACKUP_DIR -name "tg-disk-backup-*.tar.gz" -mtime +7 -delete
else
    echo "tg-disk 目录不存在，跳过备份"
fi
EOF
    
    chmod +x /opt/backup.sh
    
    # 添加到定时任务 (每天执行)
    (crontab -l 2>/dev/null; echo "0 1 * * * /opt/backup.sh >> /var/log/backup.log 2>&1") | crontab -
    
    echo -e "${GREEN}✅ 备份脚本创建完成${NC}"
    echo "  - 每天凌晨1点自动备份"
    echo "  - 备份目录: /opt/backups"
    echo "  - 运行命令: /opt/backup.sh"
    echo ""
}

# 显示优化结果
show_optimization_results() {
    echo -e "${GREEN}🎉 VPS 优化完成!${NC}"
    echo "=================================="
    
    echo -e "${BLUE}📋 已完成的优化:${NC}"
    echo "  ✅ 系统更新"
    echo "  ✅ 内核参数优化"
    echo "  ✅ 系统限制优化"
    echo "  ✅ SSH 安全配置"
    echo "  ✅ 防火墙配置"
    echo "  ✅ 监控工具安装"
    echo "  ✅ 自动清理配置"
    echo "  ✅ 日志轮转配置"
    echo "  ✅ 性能调优配置"
    echo "  ✅ 监控脚本创建"
    echo "  ✅ 备份脚本创建"
    
    echo ""
    echo -e "${BLUE}🔧 管理命令:${NC}"
    echo "  - 系统监控: /opt/monitor.sh"
    echo "  - 手动备份: /opt/backup.sh"
    echo "  - 系统清理: /opt/cleanup.sh"
    echo "  - 性能调优: /opt/performance-tune.sh"
    echo "  - 查看定时任务: crontab -l"
    echo "  - 查看系统日志: journalctl -f"
    
    echo ""
    echo -e "${BLUE}📊 监控端口:${NC}"
    echo "  - Node Exporter: http://your-ip:9100/metrics"
    echo "  - tg-disk: http://your-ip:8080"
    echo "  - Nginx: http://your-ip (80/443)"
    
    echo ""
    echo -e "${YELLOW}⚠️  重要提醒:${NC}"
    echo "  1. 请确保已配置 SSH 密钥登录"
    echo "  2. 定期检查备份文件"
    echo "  3. 监控系统资源使用情况"
    echo "  4. 及时更新系统和安全补丁"
    echo "  5. 定期查看系统日志"
    
    echo ""
    echo -e "${GREEN}🚀 VPS 已优化完成，可以投入生产使用!${NC}"
}

# 主函数
main() {
    show_system_info
    update_system
    optimize_kernel
    optimize_limits
    secure_ssh
    setup_firewall
    install_monitoring
    setup_cleanup
    setup_logrotate
    performance_tuning
    create_monitoring_script
    create_backup_script
    show_optimization_results
}

# 执行主函数
main "$@"