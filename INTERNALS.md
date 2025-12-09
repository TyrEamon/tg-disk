# tg-disk 内部原理深度分析

## 项目概述

tg-disk 是一个创新的 Go 语言应用，将 Telegram 转化为无限容量的文件存储系统。通过 Telegram Bot API 将文件存储在 Telegram 云端，并提供 Web 界面进行文件上传和下载。

## 核心架构

### 系统架构图

```mermaid
graph TB
    subgraph 前端层
        UI[Web UI: login.html, upload.html]
        Session[sessionStorage]
    end

    subgraph HTTP服务层
        H1[/verify - 密码验证/]
        H2[/upload - 文件上传/]
        H3[/d - 文件下载/]
        Static[静态文件服务]
    end

    subgraph Telegram Bot层
        Bot[Bot API客户端]
        Updates[消息监听]
        GetCmd[/get命令处理/]
    end

    subgraph 存储层
        Files[文件分块存储]
        Manifest[fileAll.txt 清单]
        Meta[元数据管理]
    end

    UI --> H1
    UI --> H2
    UI --> H3
    H1 --> Session
    H2 --> Bot
    H2 --> Files
    H2 --> Manifest
    H3 --> Bot
    H3 --> Files
    H3 --> Manifest
    Bot --> Updates
    Updates --> GetCmd
    GetCmd --> Bot
```

### 组件关系

```mermaid
erDiagram
    WEB_CLIENT ||--o{ HTTP_API : "调用"
    HTTP_API ||--o| TELEGRAM_BOT : "使用"
    HTTP_API ||--o{ FILE_SYSTEM : "临时存储"
    TELEGRAM_BOT ||--o{ TELEGRAM_API : "上传/下载"
    TELEGRAM_API ||--o{ TELEGRAM_CHAT : "存储文件"
    FILE_SYSTEM ||--o| MANIFEST : "生成"
    MANIFEST ||--o{ TELEGRAM_CHAT : "上传"
```

## 核心代码分析

### 主要数据结构

#### UploadResult
```go
type UploadResult struct {
    Filename    string `json:"filename"`
    FileID      string `json:"file_id"`
    DownloadURL string `json:"download_url"`
}
```
- **用途**: HTTP API 返回的上传结果
- **字段**: 
  - `Filename`: 原始文件名
  - `FileID`: Telegram 文件 ID（小文件）或 fileAll.txt 的 ID（大文件）
  - `DownloadURL`: 可直接访问的下载链接

#### staticFS
```go
type staticFS struct {
    fs http.FileSystem
}
```
- **用途**: 自定义静态文件系统包装器
- **功能**: 自动为路径添加 `static/` 前缀，简化文件服务配置

### 全局变量

```go
var (
    bot           *tgbotapi.BotAPI      // Telegram Bot 实例
    chatID        int64                // 目标聊天 ID（用户 ID）
    accessPwd     string               // 访问密码
    threadNumbers = 4                  // 并发线程数（硬编码）
)
```

## 应用启动流程

### 启动时序图

```mermaid
sequenceDiagram
    participant Main as main()
    participant Flag as 命令行参数
    participant Env as 环境变量
    participant Bot as Bot初始化
    participant API as HTTP服务
    
    Main->>Flag: 解析参数
    Main->>Env: 加载.env文件
    Main->>Bot: 创建Bot实例（带代理）
    Main->>Bot: 启动消息监听goroutine
    Main->>API: 注册路由处理器
    Main->>API: 启动HTTP服务器
    Bot->>Telegram: 发送启动通知
    Bot->>Telegram: 监听消息更新
```

### 配置加载流程

```mermaid
graph LR
    A[main()启动] --> B{外部.env存在?}
    B -->|是| C[加载外部.env]
    B -->|否| D[读取嵌入的.env]
    C --> E[解析环境变量]
    D --> E
    E --> F{命令行参数存在?}
    F -->|是| G[覆盖环境变量]
    F -->|否| H[保留环境变量]
    G --> I[验证必需配置]
    H --> I
    I --> J[初始化Bot]
    J --> K[启动服务]
```

**配置优先级**: 命令行参数 > 外部.env > 嵌入.env

**必需配置项**:
- `BOT_TOKEN`: Telegram Bot Token
- `CHAT_ID`: 目标用户/聊天 ID
- `ACCESS_PWD`: 访问密码
- `PORT`: 服务端口号（默认 8080）

### 代理配置逻辑

```go
if proxyStr != "" {
    // 创建带代理的HTTP客户端
    client := &http.Client{
        Transport: &http.Transport{
            Proxy: http.ProxyURL(proxyURL),
        },
    }
    bot, err = tgbotapi.NewBotAPIWithClient(botToken, tgbotapi.APIEndpoint, client)
    
    // 同时设置默认HTTP传输层为代理
    http.DefaultTransport = &http.Transport{
        Proxy: http.ProxyURL(proxyURL),
    }
}
```

**注意**: HTTP 代理同时应用于 Bot API 请求和普通 HTTP 请求

## 上传流程深度解析

### 小文件上传（≤20MB）

```mermaid
sequenceDiagram
    participant Client as 客户端
    participant Server as HTTP服务
    participant FS as 临时文件系统
    participant Bot as Telegram Bot
    participant TG as Telegram API
    
    Client->>Server: POST /upload (小文件)
    Server->>Server: 验证密码
    Server->>FS: 创建临时文件
    Server->>FS: 写入文件内容
    Server->>Bot: 上传文件到 Telegram
    Bot->>TG: sendDocument
    TG-->>Bot: 返回 file_id
    Bot-->>Server: file_id
    Server->>FS: 删除临时文件
    Server->>Client: 返回 UploadResult
```

**小文件代码路径**:
1. `handleUpload()` → 检查 `filesize <= chunkSize (20MB)`
2. 创建临时文件：`os.MkdirTemp()` 和 `os.Create()`
3. 写入文件内容：`io.Copy(tmp, file)`
4. 直接上传：`bot.Send(doc)`
5. 提取 file_id：从返回的 Message 中获取
6. 返回结果：生成带 filename 参数的下载链接

### 大文件分块上传（>20MB）

```mermaid
sequenceDiagram
    participant Client as 客户端
    participant Server as HTTP服务
    participant FS as 临时文件系统
    participant Bot as Telegram Bot
    participant TG as Telegram API
    
    Client->>Server: POST /upload (大文件)
    Server->>Server: 验证密码
    Server->>FS: 创建临时目录
    Server->>FS: 分块读取 (20MB每块)
    loop 每个分块
        Server->>FS: 写入 blob_i
    end
    
    loop 并行上传
        Server->>Bot: 上传 blob_i
        Bot->>TG: sendDocument (blob)
        TG-->>Bot: 返回 file_id_i
    end
    
    Server->>Server: 等待所有上传完成
    Server->>FS: 生成 fileAll.txt
    Server->>FS: 写入: [文件名, file_id_1, file_id_2, ...]
    Server->>Bot: 上传 fileAll.txt
    Bot->>TG: sendDocument
    TG-->>Bot: 返回 file_id_all
    Server->>FS: 清理临时目录
    Server->>Client: 返回 UploadResult (不带 filename 参数)
```

**分块逻辑详解**:

```go
const chunkSize = 20 * 1024 * 1024  // 20MB
buf := make([]byte, chunkSize)

for {
    n, err := io.ReadFull(file, buf)
    // 处理 n 字节数据
    // n < chunkSize 表示读取完成
}
```

**并行上传逻辑**:

```go
sem := make(chan struct{}, threadNumbers)  // 限制并发数
var wg sync.WaitGroup

for i, chunkPath := range chunkPaths {
    wg.Add(1)
    sem <- struct{}{}  // 获取信号量
    
    go func(i int, path string) {
        defer wg.Done()
        defer func() { <-sem }()  // 释放信号量
        
        doc := tgbotapi.NewDocument(chatID, tgbotapi.FilePath(path))
        doc.Caption = "blob"
        msg, err := bot.Send(doc)
        // 保存返回的 file_id
    }(i, chunkPath)
}
wg.Wait()
```

### fileAll.txt 格式规范

**文件结构**:
```
原始文件名.扩展名
file_id_1
file_id_2
file_id_3
...
```

**示例**:
```
ubuntu-22.04.iso
AQADBAADfjEAAs9mMUuB9wY3JcO1KwI
AQADBAADfjEAAs9mMUuB9wY3JcO1KwI
AQADBAADfjEAAs9mMUuB9wY3JcO1KwI
```

**生成代码**:
```go
builder := strings.Builder{}
builder.WriteString(origFilename + "\n")
for _, fid := range fileIDs {
    builder.WriteString(fid + "\n")
}
os.WriteFile(metaPath, []byte(builder.String()), 0644)
```

**用途**: 
- 第 1 行: 原始文件名（包含扩展名）
- 后续行: 每个分块对应的 Telegram file_id
- 下载时通过解析此文件重建原始文件

## 下载流程深度解析

### 单文件下载（小文件）

```mermaid
sequenceDiagram
    participant Client as 客户端
    participant Server as HTTP服务
    participant Bot as Telegram Bot
    participant TG as Telegram CDN
    
    Client->>Server: GET /d?file_id=xxx&filename=test.zip
    Server->>Server: 验证 file_id 和 filename
    Server->>Bot: bot.GetFile(fileID)
    Bot->>TG: 获取文件信息
    TG-->>Bot: 返回文件路径
    Server->>TG: HTTP GET 下载
    TG-->>Server: 文件流
    Server->>Server: 设置 Content-Type
    Server->>Server: 设置 Content-Disposition
    Server->>Client: 返回文件流
```

**关键逻辑**:
1. 检查 `filename` 参数存在 → 小文件模式
2. 获取文件信息：`bot.GetFile(tgbotapi.FileConfig{FileID: fileID})`
3. 构造下载 URL：`https://api.telegram.org/file/bot{token}/{file_path}`
4. 代理下载：`http.Get(url)`，流式传输到客户端
5. 自动检测 MIME 类型并设置 Content-Type
6. 可预览文件（图片/视频/音频/PDF）不强制下载

### 大文件重组下载

```mermaid
sequenceDiagram
    participant Client as 客户端
    participant Server as HTTP服务
    participant Bot as Telegram Bot
    participant TG as Telegram CDN
    
    Client->>Server: GET /d?file_id=fileAll.txt
    Server->>Bot: bot.GetFile(fileID)
    Bot->>TG: 下载 fileAll.txt
    TG-->>Server: 文件内容
    Server->>Server: 解析文件结构
    Server->>Server: 提取文件名和 file_id 列表
    
    loop 并行下载分块
        Server->>Bot: bot.GetFile(blob_id)
        Server->>TG: 下载分块
        TG-->>Server: 分块数据
    end
    
    Server->>Server: 等待所有分块下载
    Server->>Server: 按顺序写入响应
    Server->>Client: 重组后的完整文件
```

**重组逻辑详解**:

```go
// 1. 下载并解析 fileAll.txt
tgFile, _ := bot.GetFile(tgbotapi.FileConfig{FileID: fileID})
url := fmt.Sprintf("https://api.telegram.org/file/bot%s/%s", bot.Token, tgFile.FilePath)
resp, _ := http.Get(url)
linesBytes, _ := io.ReadAll(resp.Body)

linesStr := strings.Split(strings.TrimSpace(string(linesBytes)), "\n")
origFilename := linesStr[0]      // 原始文件名
blobFileIDs := linesStr[1:]      // 所有分块 ID

// 2. 并行下载所有分块
var partData = make([][]byte, len(blobFileIDs))
var wg sync.WaitGroup

for i, fid := range blobFileIDs {
    wg.Add(1)
    go func(index int, fileID string) {
        defer wg.Done()
        
        tgBlob, _ := bot.GetFile(tgbotapi.FileConfig{FileID: fileID})
        blobURL := fmt.Sprintf("https://api.telegram.org/file/bot%s/%s", bot.Token, tgBlob.FilePath)
        resp, _ := http.Get(blobURL)
        data, _ := io.ReadAll(resp.Body)
        partData[index] = data  // 按索引存储
    }(i, fid)
}
wg.Wait()

// 3. 顺序写入响应
for i, data := range partData {
    w.Write(data)
    flusher.Flush()  // 立即发送给客户端
}
```

**关键特性**:
- **并发下载**: 使用 goroutine 并行下载所有分块
- **顺序重组**: 必须按索引顺序写入，保证文件完整性
- **流式输出**: 使用 `http.Flusher` 逐块发送，减少内存占用
- **断点续传支持**: 设置 `Accept-Ranges: bytes` 头部

## Bot 命令处理流程

### /get 命令实现

```mermaid
sequenceDiagram
    participant User as Telegram用户
    participant Bot as TG Bot
    participant API as HTTP服务
    participant TG as Telegram API
    
    User->>Bot: 回复文件消息 + /get
    Bot->>Bot: 检查是否为私聊
    Bot->>Bot: 检查用户权限（From.ID == chatID）
    Bot->>Bot: 提取文件信息（Document/Video/Audio/Animation/Sticker）
    Bot->>Bot: 检查 BASE_URL 配置
    Bot->>Bot: 构造下载链接
    
    alt 小文件
        Bot->>User: /d?file_id=xxx&filename=xxx
    else 大文件（fileAll.txt）
        Bot->>User: /d?file_id=xxx
    end
```

**支持的文件类型**:
- `Document` - 普通文档
- `Video` - 视频文件
- `Audio` - 音频文件
- `Animation` - GIF/动画
- `Sticker` - 贴纸（使用 Emoji 作为文件名）

**权限控制**:
```go
if update.Message.From.ID != chatID {
    bot.Send(tgbotapi.NewMessage(update.Message.From.ID, "您无权限使用此机器人"))
    continue
}
```

**链接生成逻辑**:
```go
if fileName == "fileAll.txt" {
    downloadURL = fmt.Sprintf("%s/d?file_id=%s", baseURL, fileID)
} else {
    downloadURL = fmt.Sprintf("%s/d?file_id=%s&filename=%s", 
        baseURL, fileID, url.QueryEscape(fileName))
}
```

## 核心算法和机制

### 并发控制（信号量模式）

```go
sem := make(chan struct{}, threadNumbers)  // 缓冲通道作为信号量

for i, chunkPath := range chunkPaths {
    wg.Add(1)
    sem <- struct{}{}  // P操作：获取信号量（阻塞）
    
    go func(i int, path string) {
        defer wg.Done()
        defer func() { <-sem }()  // V操作：释放信号量
        
        // 上传逻辑
    }(i, chunkPath)
}
```

**优势**:
- 防止 Telegram API 限流（官方限制 20-30 请求/秒）
- 控制内存使用，避免过多 goroutine
- 提高吞吐量和响应速度

### MIME 类型检测和优化

```go
ext := filepath.Ext(filename)
contentType := mime.TypeByExtension(ext)

// 特殊处理常见媒体类型
switch contentType {
case "":
    if strings.Contains(ext, ".mp3") {
        contentType = "audio/mpeg"
    } else if strings.Contains(ext, ".flac") {
        contentType = "audio/x-flac"
    } else if strings.Contains(ext, ".mp4") {
        contentType = "video/mp4"
    } else {
        contentType = "application/octet-stream"
    }
case "image/gif":
    contentType = "image/gif"  // 可能实际使用 video/mp4
}

// 设置 Content-Disposition
if !isPreviewable(contentType) {
    w.Header().Set("Content-Disposition", 
        fmt.Sprintf("attachment; filename=\"%s\"", filename))
}
```

**可预览类型**:
- `image/*` - 所有图片格式
- `video/*` - 所有视频格式
- `audio/*` - 所有音频格式
- `application/pdf` - PDF 文档

### 错误处理和清理机制

**临时文件清理**:
```go
defer func() {
    os.RemoveAll(tmpDir)  // 函数退出时自动清理
}()
```

**上传失败处理**:
```go
for _, res := range results {
    if res.Err != nil {
        http.Error(w, fmt.Sprintf("第 %d 个分块上传失败: %v", 
            res.Index, res.Err), http.StatusInternalServerError)
        return
    }
}
```

## 性能和可靠性分析

### 并发性能

**上传性能**:
- **瓶颈**: Telegram Bot API 限速（约 20-30 请求/秒）
- **优化**: 固定 4 线程并发（经验值）
- **内存**: 流式读取，峰值内存 20MB × 4 = 80MB
- **网络**: 每个 chunk 独立上传，失败单点不影响其他

**下载性能**:
- **并发度**: 所有分块并行下载
- **内存**: 全部加载到内存再输出（可优化为流式）
- **瓶颈**: Telegram CDN 带宽 + 本地网络

### 可靠性机制

1. **上传可靠性**:
   - 临时文件确保本地完整性
   - 分块独立上传，失败隔离
   - fileAll.txt 作为原子性元数据
   - 元数据本身也是 Telegram 文件，持久保存

2. **下载可靠性**:
   - 自动检测 fileAll.txt 模式
   - 分块并行下载，提高效率
   - 按索引重组，保证顺序正确

3. **错误恢复**:
   - 任何阶段失败 → 返回 HTTP 错误
   - 临时文件自动清理
   - 不留下中间状态

### 内存使用分析

**上传内存占用**:
```go
buf := make([]byte, chunkSize)  // 20MB 缓冲区
// 实际占用: 20MB × 4线程 = 80MB 峰值
```

**下载内存占用**:
```go
partData := make([][]byte, len(blobFileIDs))  // 存储所有分块
// 风险: 大文件可能导致 OOM，建议改为流式处理
```

**优化建议**: 
- 下载时采用类似上传的流式模式
- 边下载边发送，减少内存占用
- 需要改造 handleDownload 函数

## 安全机制

### 访问控制

1. **Web 界面密码验证**:
   - `/verify` 端点验证密码
   - 密码存储在 sessionStorage（客户端）
   - 每次上传请求携带密码

2. **Bot 权限控制**:
   - 只允许指定 `chatID` 的用户使用
   - 硬编码在配置中

3. **请求验证**:
   ```go
   if r.FormValue("pwd") != accessPwd {
       http.Error(w, "密码错误", http.StatusUnauthorized)
       return
   }
   ```

### 数据安全

- **文件存储**: Telegram 云端，端到端加密（Secret Chat 级别）
- **传输**: HTTPS（Telegram API）
- **访问**: 需要 file_id + filename（双重验证）

## 数据结构和文件格式

### fileAll.txt 详解

**文件格式**:
```
第1行: 原始文件名（包含扩展名）
第2-n行: 每个分块的 Telegram file_id
```

**示例**:
```
my-large-video.mp4
AQADBAADfjEAAs9mMUuB9wY3JcO1KwI
AQADBAADfjEAAs9mMUuB9wY3JcO1KwI
AQADBAADfjEAAs9mMUuB9wY3JcO1KwI
```

**与 Telegram 的关系**:
```
fileAll.txt (Telegram文件)
    ↓ file_id
├── 文件名 (metadata)
├── file_id_1 → blob_1 (Telegram文件)
├── file_id_2 → blob_2 (Telegram文件)
└── file_id_n → blob_n (Telegram文件)
```

### 临时文件结构

```
/tmp/upload_xxxxxx/
├── 文件名.ext      (小文件模式)
├── blob_0         (第1个分块)
├── blob_1         (第2个分块)
├── ...
└── fileAll.txt    (元数据清单)
```

## 部署和运维

### Docker 部署架构

```mermaid
graph TB
    subgraph 宿主机
        Nginx[Nginx反向代理]
        Env[.env配置文件]
    end

    subgraph Docker容器
        App[tg-disk二进制]
        DotEnv[/.env]
    end

    Internet --> Nginx
    Nginx --> App
    Env -->|卷挂载| DotEnv
    App -->|HTTPS| Telegram_API
    App -->|监听| 8080端口
```

### 配置管理

**环境变量说明**:
| 变量 | 说明 | 必需 | 示例 |
|------|------|------|------|
| `PORT` | 服务端口号 | 否 | 8080 |
| `BOT_TOKEN` | Telegram Bot Token | 是 | 7430196666:AAHgQ... |
| `CHAT_ID` | Telegram 用户/聊天 ID | 是 | 6194666666 |
| `ACCESS_PWD` | Web 访问密码 | 是 | yohann |
| `PROXY` | HTTP 代理地址 | 否 | http://127.0.0.1:10808 |
| `BASE_URL` | 服务基础 URL（用于 Bot 回复） | 否 | https://my.domain.com |

### 日志和监控

**日志输出示例**:
```
2024/01/01 10:00:00 使用外部 .env 配置
2024/01/01 10:00:01 🤖tg-disk服务启动成功🎉🎉
2024/01/01 10:00:15 开始下载合并大文件，文件名: ubuntu.iso，共 15 个分块
2024/01/01 10:00:20 写入分块 1/15 字节数: 20971520
2024/01/01 10:00:25 写入分块 2/15 字节数: 20971520
2024/01/01 10:00:30 大文件合并下载完成: ubuntu.iso
```

**监控指标**:
- 上传/下载请求数
- 文件大小分布
- 分块数量统计
- Telegram API 响应时间
- 错误率分析

## 已知限制和优化建议

### 当前限制

1. **文件大小**: 受 Telegram Bot API 限制，单文件最大 20MB
2. **并发数**: 硬编码为 4，不能动态调整
3. **下载内存**: 大文件重组时全部加载到内存
4. **错误重试**: 没有实现自动重试机制
5. **断点续传**: 不支持多 Range 请求

### 优化建议

1. **动态并发控制**:
   ```go
   // 根据文件大小和网络状况动态调整
   threadNumbers := getOptimalConcurrency(fileSize)
   ```

2. **流式下载重组**:
   ```go
   // 边下载边发送，降低内存占用
   for _, fid := range blobFileIDs {
       chunk := downloadChunk(fid)
       w.Write(chunk)
       flusher.Flush()
   }
   ```

3. **断点续传支持**:
   ```go
   // 支持 HTTP Range 请求
   rangeHeader := r.Header.Get("Range")
   if rangeHeader != "" {
       // 解析 Range，只返回部分数据
   }
   ```

4. **错误重试机制**:
   ```go
   // 上传失败时自动重试
   for attempt := 0; attempt < 3; attempt++ {
       if err := uploadChunk(); err == nil {
           break
       }
       time.Sleep(time.Second * time.Duration(attempt+1))
   }
   ```

5. **压缩支持**:
   - 对文本文件自动压缩
   - 减少分块数量和传输时间

## 核心函数索引

### HTTP 处理器

| 函数 | 路径 | 方法 | 功能 |
|------|------|------|------|
| `handleVerify` | `/verify` | POST | 验证访问密码 |
| `handleUpload` | `/upload` | POST | 处理文件上传 |
| `handleDownload` | `/d` | GET | 处理文件下载 |

### 主要函数

```go
// 配置和初始化
func main()                                       // 应用入口
func overrideEnv(key, value string)               // 覆盖环境变量

// HTTP处理
func handleUpload(w http.ResponseWriter, r *http.Request)    // 上传处理
func handleDownload(w http.ResponseWriter, r *http.Request)  // 下载处理
func handleVerify(w http.ResponseWriter, r *http.Request)    // 验证处理

// 工具函数
func getScheme(r *http.Request) string           // 获取请求协议
func isPreviewable(contentType string) bool     // 判断内容是否可预览
func GetMaxConcurrency() int                     // 计算最大并发（未使用）
```

### 代码行数统计

- **main.go**: 670 行
- **static/login.html**: 109 行
- **static/upload.html**: 258 行
- **总计**: ~1,037 行

## 总结

tg-disk 通过巧妙利用 Telegram Bot API 的限制和特性，实现了一个轻量级、无限容量的文件存储系统。核心创新点在于：

1. **分块存储**: 绕过 20MB 单文件限制
2. **并行传输**: 提高上传/下载效率
3. **元数据清单**: fileAll.txt 作为文件映射表
4. **极简架构**: 单文件 + 静态前端，部署简单

尽管存在一些限制（内存占用、无断点续传），但整体设计精巧，代码结构清晰，非常适合作为个人文件存储解决方案。
