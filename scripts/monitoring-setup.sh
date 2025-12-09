#!/bin/bash
# 监控系统配置脚本 for tg-disk
# 配置 Prometheus + Grafana 监控

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}📊 tg-disk 监控系统配置脚本${NC}"
echo "=================================="

# 配置变量
MONITORING_DIR="./monitoring"
PROMETHEUS_PORT=9090
GRAFANA_PORT=3000

# 创建目录结构
create_directories() {
    echo -e "${YELLOW}📁 创建监控配置目录...${NC}"
    
    mkdir -p $MONITORING_DIR/{prometheus,grafana/provisioning/{datasources,dashboards},alertmanager}
    
    echo -e "${GREEN}✅ 目录结构创建完成${NC}"
}

# 配置 Prometheus
setup_prometheus() {
    echo -e "${YELLOW}⚙️ 配置 Prometheus...${NC}"
    
    cat > $MONITORING_DIR/prometheus/prometheus.yml << 'EOF'
# Prometheus 配置文件
global:
  scrape_interval: 15s
  evaluation_interval: 15s

rule_files:
  - "rules/*.yml"

alerting:
  alertmanagers:
    - static_configs:
        - targets:
          - alertmanager:9093

scrape_configs:
  # Prometheus 自身监控
  - job_name: 'prometheus'
    static_configs:
      - targets: ['localhost:9090']

  # tg-disk 应用监控
  - job_name: 'tg-disk'
    static_configs:
      - targets: ['host.docker.internal:8080']
    metrics_path: '/metrics'
    scrape_interval: 30s

  # Node Exporter (系统监控)
  - job_name: 'node-exporter'
    static_configs:
      - targets: ['host.docker.internal:9100']

  # cAdvisor (容器监控)
  - job_name: 'cadvisor'
    static_configs:
      - targets: ['cadvisor:8080']

  # Redis 监控
  - job_name: 'redis'
    static_configs:
      - targets: ['redis:6379']
    metrics_path: '/metrics'
EOF

    # 创建告警规则
    mkdir -p $MONITORING_DIR/prometheus/rules
    cat > $MONITORING_DIR/prometheus/rules/tg-disk.yml << 'EOF'
# tg-disk 告警规则
groups:
  - name: tg-disk
    rules:
      # 服务可用性告警
      - alert: TGDiskDown
        expr: up{job="tg-disk"} == 0
        for: 1m
        labels:
          severity: critical
        annotations:
          summary: "tg-disk 服务不可用"
          description: "tg-disk 服务已停止响应超过 1 分钟"

      # 高 CPU 使用率告警
      - alert: TGDiskHighCPU
        expr: rate(process_cpu_seconds_total{job="tg-disk"}[5m]) * 100 > 80
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "tg-disk CPU 使用率过高"
          description: "tg-disk CPU 使用率超过 80% 持续 5 分钟"

      # 高内存使用率告警
      - alert: TGDiskHighMemory
        expr: (process_resident_memory_bytes{job="tg-disk"} / 1024 / 1024) > 400
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "tg-disk 内存使用率过高"
          description: "tg-disk 内存使用超过 400MB"

      # 上传失败率告警
      - alert: TGDiskHighUploadFailure
        expr: rate(tg_disk_upload_failures_total{job="tg-disk"}[5m]) > 0.1
        for: 2m
        labels:
          severity: warning
        annotations:
          summary: "tg-disk 上传失败率过高"
          description: "tg-disk 上传失败率超过 10%"

      # 下载失败率告警
      - alert: TGDiskHighDownloadFailure
        expr: rate(tg_disk_download_failures_total{job="tg-disk"}[5m]) > 0.1
        for: 2m
        labels:
          severity: warning
        annotations:
          summary: "tg-disk 下载失败率过高"
          description: "tg-disk 下载失败率超过 10%"
EOF

    echo -e "${GREEN}✅ Prometheus 配置完成${NC}"
}

# 配置 Grafana
setup_grafana() {
    echo -e "${YELLOW}🎨 配置 Grafana...${NC}"
    
    # 数据源配置
    cat > $MONITORING_DIR/grafana/provisioning/datasources/prometheus.yml << 'EOF'
apiVersion: 1

datasources:
  - name: Prometheus
    type: prometheus
    access: proxy
    url: http://prometheus:9090
    isDefault: true
    editable: true
EOF

    # 仪表板配置
    cat > $MONITORING_DIR/grafana/provisioning/dashboards/dashboard.yml << 'EOF'
apiVersion: 1

providers:
  - name: 'default'
    orgId: 1
    folder: ''
    type: file
    disableDeletion: false
    updateIntervalSeconds: 10
    allowUiUpdates: true
    options:
      path: /etc/grafana/provisioning/dashboards
EOF

    # 创建 tg-disk 仪表板
    mkdir -p $MONITORING_DIR/grafana/provisioning/dashboards
    cat > $MONITORING_DIR/grafana/provisioning/dashboards/tg-disk-dashboard.json << 'EOF'
{
  "dashboard": {
    "id": null,
    "title": "tg-disk 监控仪表板",
    "tags": ["tg-disk"],
    "timezone": "browser",
    "panels": [
      {
        "id": 1,
        "title": "服务状态",
        "type": "stat",
        "targets": [
          {
            "expr": "up{job=\"tg-disk\"}",
            "refId": "A"
          }
        ],
        "fieldConfig": {
          "defaults": {
            "mappings": [
              {
                "options": {
                  "0": {
                    "text": "DOWN",
                    "color": "red"
                  },
                  "1": {
                    "text": "UP",
                    "color": "green"
                  }
                },
                "type": "value"
              }
            ]
          }
        },
        "gridPos": {
          "h": 8,
          "w": 6,
          "x": 0,
          "y": 0
        }
      },
      {
        "id": 2,
        "title": "CPU 使用率",
        "type": "graph",
        "targets": [
          {
            "expr": "rate(process_cpu_seconds_total{job=\"tg-disk\"}[5m]) * 100",
            "refId": "A"
          }
        ],
        "yAxes": [
          {
            "max": 100,
            "min": 0,
            "unit": "percent"
          }
        ],
        "gridPos": {
          "h": 8,
          "w": 9,
          "x": 6,
          "y": 0
        }
      },
      {
        "id": 3,
        "title": "内存使用量",
        "type": "graph",
        "targets": [
          {
            "expr": "process_resident_memory_bytes{job=\"tg-disk\"} / 1024 / 1024",
            "refId": "A"
          }
        ],
        "yAxes": [
          {
            "max": null,
            "min": 0,
            "unit": "MB"
          }
        ],
        "gridPos": {
          "h": 8,
          "w": 9,
          "x": 15,
          "y": 0
        }
      },
      {
        "id": 4,
        "title": "上传请求数",
        "type": "graph",
        "targets": [
          {
            "expr": "rate(tg_disk_uploads_total{job=\"tg-disk\"}[5m])",
            "refId": "A"
          }
        ],
        "yAxes": [
          {
            "max": null,
            "min": 0,
            "unit": "reqps"
          }
        ],
        "gridPos": {
          "h": 8,
          "w": 12,
          "x": 0,
          "y": 8
        }
      },
      {
        "id": 5,
        "title": "下载请求数",
        "type": "graph",
        "targets": [
          {
            "expr": "rate(tg_disk_downloads_total{job=\"tg-disk\"}[5m])",
            "refId": "A"
          }
        ],
        "yAxes": [
          {
            "max": null,
            "min": 0,
            "unit": "reqps"
          }
        ],
        "gridPos": {
          "h": 8,
          "w": 12,
          "x": 12,
          "y": 8
        }
      }
    ],
    "time": {
      "from": "now-1h",
      "to": "now"
    },
    "refresh": "30s"
  }
}
EOF

    echo -e "${GREEN}✅ Grafana 配置完成${NC}"
}

# 配置 AlertManager
setup_alertmanager() {
    echo -e "${YELLOW}🚨 配置 AlertManager...${NC}"
    
    cat > $MONITORING_DIR/alertmanager/alertmanager.yml << 'EOF'
# AlertManager 配置
global:
  smtp_smarthost: 'localhost:587'
  smtp_from: 'alerts@your-domain.com'
  smtp_auth_username: 'alerts@your-domain.com'
  smtp_auth_password: 'your-email-password'

route:
  group_by: ['alertname']
  group_wait: 10s
  group_interval: 10s
  repeat_interval: 1h
  receiver: 'web.hook'

receivers:
  - name: 'web.hook'
    email_configs:
      - to: 'admin@your-domain.com'
        subject: '[tg-disk] {{ .GroupLabels.alertname }} 告警'
        body: |
          {{ range .Alerts }}
          告警: {{ .Annotations.summary }}
          描述: {{ .Annotations.description }}
          时间: {{ .StartsAt }}
          {{ end }}
    webhook_configs:
      - url: 'http://localhost:8080/webhook'
        send_resolved: true

inhibit_rules:
  - source_match:
      severity: 'critical'
    target_match:
      severity: 'warning'
    equal: ['alertname', 'dev', 'instance']
EOF

    echo -e "${GREEN}✅ AlertManager 配置完成${NC}"
}

# 创建 Docker Compose 监控配置
create_monitoring_compose() {
    echo -e "${YELLOW}🐳 创建监控 Docker Compose 配置...${NC}"
    
    cat > $MONITORING_DIR/docker-compose.monitoring.yml << 'EOF'
# tg-disk 监控系统 Docker Compose 配置
version: '3.8'

services:
  # Prometheus
  prometheus:
    image: prom/prometheus:latest
    container_name: tg-disk-prometheus
    restart: unless-stopped
    ports:
      - "9090:9090"
    volumes:
      - ./prometheus/prometheus.yml:/etc/prometheus/prometheus.yml:ro
      - ./prometheus/rules:/etc/prometheus/rules:ro
      - prometheus-data:/prometheus
    command:
      - '--config.file=/etc/prometheus/prometheus.yml'
      - '--storage.tsdb.path=/prometheus'
      - '--web.console.libraries=/etc/prometheus/console_libraries'
      - '--web.console.templates=/etc/prometheus/consoles'
      - '--storage.tsdb.retention.time=30d'
      - '--web.enable-lifecycle'
      - '--web.enable-admin-api'
    networks:
      - monitoring

  # Grafana
  grafana:
    image: grafana/grafana:latest
    container_name: tg-disk-grafana
    restart: unless-stopped
    ports:
      - "3000:3000"
    volumes:
      - grafana-data:/var/lib/grafana
      - ./grafana/provisioning:/etc/grafana/provisioning:ro
    environment:
      - GF_SECURITY_ADMIN_PASSWORD=admin123
      - GF_USERS_ALLOW_SIGN_UP=false
      - GF_INSTALL_PLUGINS=grafana-clock-panel,grafana-simple-json-datasource
    networks:
      - monitoring
    depends_on:
      - prometheus

  # AlertManager
  alertmanager:
    image: prom/alertmanager:latest
    container_name: tg-disk-alertmanager
    restart: unless-stopped
    ports:
      - "9093:9093"
    volumes:
      - ./alertmanager/alertmanager.yml:/etc/alertmanager/alertmanager.yml:ro
      - alertmanager-data:/alertmanager
    command:
      - '--config.file=/etc/alertmanager/alertmanager.yml'
      - '--storage.path=/alertmanager'
    networks:
      - monitoring

  # Node Exporter (系统监控)
  node-exporter:
    image: prom/node-exporter:latest
    container_name: tg-disk-node-exporter
    restart: unless-stopped
    ports:
      - "9100:9100"
    command:
      - '--path.procfs=/host/proc'
      - '--path.rootfs=/rootfs'
      - '--path.sysfs=/host/sys'
      - '--collector.filesystem.mount-points-exclude=^/(sys|proc|dev|host|etc)($$|/)'
    volumes:
      - /proc:/host/proc:ro
      - /sys:/host/sys:ro
      - /:/rootfs:ro
    networks:
      - monitoring

  # cAdvisor (容器监控)
  cadvisor:
    image: gcr.io/cadvisor/cadvisor:latest
    container_name: tg-disk-cadvisor
    restart: unless-stopped
    ports:
      - "8081:8080"
    volumes:
      - /:/rootfs:ro
      - /var/run:/var/run:ro
      - /sys:/sys:ro
      - /var/lib/docker/:/var/lib/docker:ro
      - /dev/disk/:/dev/disk:ro
    privileged: true
    devices:
      - /dev/kmsg
    networks:
      - monitoring

networks:
  monitoring:
    driver: bridge

volumes:
  prometheus-data:
    driver: local
  grafana-data:
    driver: local
  alertmanager-data:
    driver: local
EOF

    echo -e "${GREEN}✅ 监控 Docker Compose 配置完成${NC}"
}

# 创建启动脚本
create_start_script() {
    echo -e "${YELLOW}🚀 创建监控启动脚本...${NC}"
    
    cat > $MONITORING_DIR/start-monitoring.sh << 'EOF'
#!/bin/bash
# 启动 tg-disk 监控系统

set -e

# 颜色定义
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${GREEN}🚀 启动 tg-disk 监控系统...${NC}"

# 进入监控目录
cd "$(dirname "$0")"

# 启动监控服务
docker-compose -f docker-compose.monitoring.yml up -d

# 等待服务启动
echo -e "${YELLOW}⏳ 等待服务启动...${NC}"
sleep 30

# 检查服务状态
echo -e "${YELLOW}🔍 检查服务状态...${NC}"
docker-compose -f docker-compose.monitoring.yml ps

# 显示访问地址
echo -e "${GREEN}✅ 监控系统启动完成!${NC}"
echo ""
echo "📊 访问地址:"
echo "  Prometheus: http://localhost:9090"
echo "  Grafana: http://localhost:3000 (admin/admin123)"
echo "  AlertManager: http://localhost:9093"
echo ""
echo "📋 管理命令:"
echo "  查看日志: docker-compose -f docker-compose.monitoring.yml logs -f [service]"
echo "  停止服务: docker-compose -f docker-compose.monitoring.yml down"
echo "  重启服务: docker-compose -f docker-compose.monitoring.yml restart [service]"
EOF

    chmod +x $MONITORING_DIR/start-monitoring.sh

    echo -e "${GREEN}✅ 启动脚本创建完成${NC}"
}

# 显示使用说明
show_usage() {
    echo -e "${GREEN}🎉 监控系统配置完成!${NC}"
    echo ""
    echo -e "${YELLOW}📋 使用说明:${NC}"
    echo "1. 进入监控目录: cd $MONITORING_DIR"
    echo "2. 启动监控系统: ./start-monitoring.sh"
    echo "3. 访问 Grafana: http://localhost:3000 (admin/admin123)"
    echo ""
    echo -e "${YELLOW}⚙️  配置说明:${NC}"
    echo "- Prometheus 配置: $MONITORING_DIR/prometheus/prometheus.yml"
    echo "- Grafana 仪表板: $MONITORING_DIR/grafana/provisioning/dashboards/"
    echo "- 告警规则: $MONITORING_DIR/prometheus/rules/"
    echo "- AlertManager 配置: $MONITORING_DIR/alertmanager/alertmanager.yml"
    echo ""
    echo -e "${YELLOW}🔧 自定义配置:${NC}"
    echo "- 修改告警邮箱: 编辑 $MONITORING_DIR/alertmanager/alertmanager.yml"
    echo "- 添加新指标: 编辑 $MONITORING_DIR/prometheus/rules/"
    echo "- 自定义仪表板: 在 Grafana 中导入或创建新仪表板"
}

# 主函数
main() {
    create_directories
    setup_prometheus
    setup_grafana
    setup_alertmanager
    create_monitoring_compose
    create_start_script
    show_usage
}

# 执行主函数
main "$@"