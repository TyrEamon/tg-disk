# tg-disk 核心代码分析

## 代码结构树

### 主程序结构

```
main.go (670行)
├── 全局变量和类型定义 (40-45行)
├── main() 主函数 (47-230行)
│   ├── 配置加载 (59-101行)
│   ├── Bot初始化 (111-140行)
│   ├── Bot消息监听goroutine (142-214行)
│   └── HTTP服务器启动 (216-229行)
├── handleUpload() 上传处理器 (238-410行)
└── handleDownload() 下载处理器 (412-589行)
    ├── 单文件下载路径 (422-463行)
    └── 大文件重组路径 (466-588行)
└── handleVerify() 验证处理器 (591-606行)
└── 工具函数 (608-669行)
```

### 前端文件结构

```
static/
├── login.html (109行)      - 登录验证页面
├── upload.html (258行)     - 文件上传页面
├── index.html              - 主页重定向
└── favicon.ico             - 网站图标
```

## 核心数据流详解

### 1. 配置加载数据流

**代码位置**: `main()` 函数 59-101行

```go
// 伪代码展示数据流
func main() {
    // 输入: 命令行参数 + .env文件 + 嵌入.env
    // 输出: 全局配置变量
    
    port := loadFromFlagOrEnv("PORT", *portFlag)
    botToken := loadFromEnv("BOT_TOKEN")
    chatID := parseInt(loadFromEnv("CHAT_ID"))
    accessPwd := loadFromEnv("ACCESS_PWD")
    proxy := loadFromEnv("PROXY")
    baseURL := loadFromEnv("BASE_URL")
    
    // 验证必需配置
    validateRequired(botToken, chatID, accessPwd)
}
```

**关键函数分析**:

```go
overrideEnv := func(key, value string) {
    if value != "" {
        os.Setenv(key, value)
    }
}
```
- **作用**: 命令行参数覆盖环境变量
- **设计模式**: 高阶函数（返回函数）
- **使用方式**: 延迟执行，在加载完环境变量后调用

### 2. Bot初始化数据流

**代码位置**: `main()` 函数 111-140行

```mermaid
sequenceDiagram
    participant main
    participant godotenv
    participant tgbotapi
    participant http.Client
    participant Telegram
    
    main->>godotenv: Load(".env")
    godotenv-->>main: envMap
    main->>tgbotapi: NewBotAPI(botToken)
    
    alt 配置了代理
        main->>http.Client: 创建带Proxy的Client
        http.Client-->>main: client
        main->>tgbotapi: NewBotAPIWithClient(token, endpoint, client)
        main->>http.DefaultTransport: 设置代理
    else 无代理
        main->>tgbotapi: NewBotAPI(botToken)
    end
    
    tgbotapi-->>main: bot实例
    main->>Telegram: bot.Send(startupMessage)
    Telegram-->>main: 确认消息
    main->>tgbotapi: NewUpdate(0)
    main->>Telegram: bot.GetUpdatesChan(u)
    Telegram-->>main: updates通道
```

**关键代码片段**:

```go
// 代理配置
if proxyStr != "" {
    proxyURL, err := url.Parse(proxyStr)
    client := &http.Client{
        Transport: &http.Transport{
            Proxy: http.ProxyURL(proxyURL),  // 设置HTTP代理
        },
    }
    bot, err = tgbotapi.NewBotAPIWithClient(botToken, tgbotapi.APIEndpoint, client)
    
    // 同时设置默认HTTP传输层（用于下载）
    http.DefaultTransport = &http.Transport{
        Proxy: http.ProxyURL(proxyURL),
    }
}
```

**设计要点**:
- 代理同时应用于 Bot API 和 HTTP 下载请求
- 使用 `NewBotAPIWithClient` 而不是 `NewBotAPI` 实现自定义 HTTP 客户端
- 支持 HTTP 代理，不支持 SOCKS5

## 核心函数深度解析

### handleUpload() - 上传处理器

**函数签名**:
```go
func handleUpload(w http.ResponseWriter, r *http.Request)
```

**功能分解**:

#### 阶段1: 请求验证 (238-246行)

```go
// 验证HTTP方法
if r.Method != http.MethodPost {
    http.Error(w, "只支持 POST", http.StatusMethodNotAllowed)
    return
}

// 验证访问密码
if r.FormValue("pwd") != accessPwd {
    http.Error(w, "密码错误", http.StatusUnauthorized)
    return
}
```

**安全考虑**:
- 只接受 POST 方法，防止 CSRF
- 密码验证在业务逻辑前进行
- 错误信息不暴露系统细节

#### 阶段2: 文件接收 (247-261行)

```go
file, header, err := r.FormFile("file")
defer file.Close()

tmpDir, err := os.MkdirTemp("", "upload_")
defer os.RemoveAll(tmpDir)
```

**关键点**:
- `defer file.Close()` 确保文件句柄关闭
- `defer os.RemoveAll(tmpDir)` 确保临时目录清理
- 即使函数中途返回，cleanup 也会执行

#### 阶段3: 分块逻辑 (263-336行)

**小文件路径** (268-310行):
```go
if filesize > 0 && filesize <= chunkSize {
    // 直接上传逻辑
    tmpPath := filepath.Join(tmpDir, origFilename)
    tmp, _ := os.Create(tmpPath)
    io.Copy(tmp, file)  // 流式复制
    
    doc := tgbotapi.NewDocument(chatID, tgbotapi.FilePath(tmpPath))
    doc.Caption = origFilename
    msg, err := bot.Send(doc)
    
    // 提取file_id（支持多种文件类型）
    var fileId string
    if msg.Document != nil {
        fileId = msg.Document.FileID
    } else if msg.Video != nil {
        fileId = msg.Video.FileID
    } else if msg.Audio != nil {
        fileId = msg.Audio.FileID
    }
    
    result := UploadResult{
        Filename:    origFilename,
        FileID:      fileId,
        DownloadURL: fmt.Sprintf("%s://%s/d?file_id=%s&filename=%s",
            getScheme(r), r.Host, fileId, origFilename),
    }
    json.NewEncoder(w).Encode(result)
    return
}
```

**大文件路径** (313-336行):
```go
// 读取文件并分块写入临时文件
chunkPaths := []string{}
buf := make([]byte, chunkSize)
index := 0

for {
    n, err := io.ReadFull(file, buf)
    if err != nil && err != io.ErrUnexpectedEOF && err != io.EOF {
        return  // 读取错误
    }
    if n == 0 {
        break  // 文件读取完成
    }
    
    chunkPath := filepath.Join(tmpDir, fmt.Sprintf("blob_%d", index))
    os.WriteFile(chunkPath, buf[:n], 0644)
    chunkPaths = append(chunkPaths, chunkPath)
    index++
    
    if err == io.EOF || n < chunkSize {
        break  // 最后一页
    }
}
```

**关键实现细节**:
- `io.ReadFull` 确保读取完整 chunkSize，除非到文件末尾
- 使用 `err == io.EOF || n < chunkSize` 判断文件结束
- 分块文件命名为 `blob_0`, `blob_1`, ...

#### 阶段4: 并行上传 (339-377行)

**并发控制实现**:
```go
type uploadResult struct {
    Index  int
    FileID string
    Err    error
}

results := make([]uploadResult, len(chunkPaths))
var wg sync.WaitGroup
sem := make(chan struct{}, threadNumbers)  // 信号量

for i, chunkPath := range chunkPaths {
    wg.Add(1)
    sem <- struct{}{}  // P操作
    
    go func(i int, path string) {
        defer wg.Done()
        defer func() { <-sem }()  // V操作
        
        doc := tgbotapi.NewDocument(chatID, tgbotapi.FilePath(path))
        doc.Caption = "blob"
        msg, err := bot.Send(doc)
        
        if err != nil {
            results[i] = uploadResult{Index: i, Err: fmt.Errorf("上传失败: %v", err)}
            return
        }
        results[i] = uploadResult{Index: i, FileID: msg.Document.FileID}
    }(i, chunkPath)
}

wg.Wait()
```

**并发模式分析**:

```mermaid
graph TB
    subgraph 工作者池
        W1[Worker 1]
        W2[Worker 2]
        W3[Worker 3]
        W4[Worker 4]
    end
    
    subgraph 信号量
        S1[(槽位1)]
        S2[(槽位2)]
        S3[(槽位3)]
        S4[(槽位4)]
    end
    
    subgraph 任务队列
        T1[Task 1: blob_0]
        T2[Task 2: blob_1]
        T3[Task 3: blob_2]
        T4[Task 4: blob_3]
        T5[Task 5: blob_4]
        T6[Task 6: blob_5]
    end
    
    T1 --> S1
    S1 --> W1
    W1 --> S1
    S1 --> T4
    T4 --> S1
    S1 --> W1
    
    style S1 fill:#4CAF50
    style S2 fill:#4CAF50
    style S3 fill:#4CAF50
    style S4 fill:#4CAF50
```

**错误处理策略**:
```go
// 统一检查所有结果
for _, res := range results {
    if res.Err != nil {
        http.Error(w, fmt.Sprintf("第 %d 个分块上传失败: %v", 
            res.Index, res.Err), http.StatusInternalServerError)
        return  // 任何一个失败就整体失败
    }
    fileIDs = append(fileIDs, res.FileID)
}
```

**设计特点**:
- 全真或全假（All-or-nothing）策略
- 不提供部分上传的恢复机制
- 临时文件和元数据同时清理

#### 阶段5: 元数据生成和上传 (379-410行)

**fileAll.txt 生成**:
```go
builder := strings.Builder{}
builder.WriteString(origFilename + "\n")
for _, fid := range fileIDs {
    builder.WriteString(fid + "\n")
}

metaPath := filepath.Join(tmpDir, "fileAll.txt")
os.WriteFile(metaPath, []byte(builder.String()), 0644)
```

**fileAll.txt 上传**:
```go
metaDoc := tgbotapi.NewDocument(chatID, tgbotapi.FilePath(metaPath))
metaDoc.Caption = origFilename
msg, err := bot.Send(metaDoc)
```

**关键点**:
- Caption 设为原始文件名，方便 Bot 命令直接识别
- fileAll.txt 的 file_id 作为最终返回的 file_id

### handleDownload() - 下载处理器

**函数签名**:
```go
func handleDownload(w http.ResponseWriter, r *http.Request)
```

**功能分解**:

#### 小文件路径 (422-463行)

**协议判断逻辑**:
```go
fileID := r.URL.Query().Get("file_id")
filename := r.URL.Query().Get("filename")

// filename 存在 → 小文件模式
if filename != "" {
    tgFile, err := bot.GetFile(tgbotapi.FileConfig{FileID: fileID})
    url := fmt.Sprintf("https://api.telegram.org/file/bot%s/%s", bot.Token, tgFile.FilePath)
    resp, err := http.Get(url)
    defer resp.Body.Close()
    
    // MIME类型检测
    ext := filepath.Ext(filename)
    contentType := mime.TypeByExtension(ext)
    
    // 特殊处理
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
    }
    
    w.Header().Set("Content-Type", contentType)
    if !isPreviewable(contentType) {
        w.Header().Set("Content-Disposition", 
            fmt.Sprintf("attachment; filename=\"%s\"", filename))
    }
    w.Header().Set("Accept-Ranges", "bytes")
    io.Copy(w, resp.Body)  // 流式传输
    return
}
```

**MIME类型检测逻辑**:
```go
func isPreviewable(contentType string) bool {
    return strings.HasPrefix(contentType, "image/") ||
        strings.HasPrefix(contentType, "video/") ||
        strings.HasPrefix(contentType, "audio/") ||
        contentType == "application/pdf"
}
```

**用户体验优化**:
- 可预览文件（图片、视频、PDF）直接展示
- 其他文件强制下载（Content-Disposition: attachment）
- 支持断点续传（Accept-Ranges 头部）

#### 大文件重组路径 (466-588行)

**fileAll.txt 下载和解析**:
```go
tgFile, err := bot.GetFile(tgbotapi.FileConfig{FileID: fileID})
url := fmt.Sprintf("https://api.telegram.org/file/bot%s/%s", bot.Token, tgFile.FilePath)
resp, err := http.Get(url)
defer resp.Body.Close()

linesBytes, err := io.ReadAll(resp.Body)
linesStr := strings.Split(strings.TrimSpace(string(linesBytes)), "\n")

// 清理空行
var cleanLines []string
for _, line := range linesStr {
    line = strings.TrimSpace(line)
    if line != "" {
        cleanLines = append(cleanLines, line)
    }
}

origFilename := cleanLines[0]
blobFileIDs := cleanLines[1:]
```

**并行下载实现**:
```go
type result struct {
    index int
    data  []byte
    err   error
}

var (
    wg          sync.WaitGroup
    sem         = make(chan struct{}, threadNumbers)
    partData    = make([][]byte, len(blobFileIDs))
    downloadErr error
)

for i, fid := range blobFileIDs {
    wg.Add(1)
    sem <- struct{}{}
    
    go func(index int, fileID string) {
        defer wg.Done()
        defer func() { <-sem }()
        
        // 错误处理
        defer func() {
            if r := recover(); r != nil {
                downloadErr = fmt.Errorf("Panic in goroutine: %v", r)
            }
        }()
        
        tgBlob, err := bot.GetFile(tgbotapi.FileConfig{FileID: fileID})
        blobURL := fmt.Sprintf("https://api.telegram.org/file/bot%s/%s", bot.Token, tgBlob.FilePath)
        resp, err := http.Get(blobURL)
        defer resp.Body.Close()
        
        data, err := io.ReadAll(resp.Body)
        partData[index] = data
    }(i, fid)
}

wg.Wait()
```

**流式写入响应**:
```go
flusher, ok := w.(http.Flusher)
if !ok {
    http.Error(w, "服务器不支持 Flush", http.StatusInternalServerError)
    return
}

w.Header().Set("Content-Disposition", fmt.Sprintf("attachment; filename=\"%s\"", origFilename))
w.Header().Set("Content-Type", "application/octet-stream")
w.Header().Set("Accept-Ranges", "bytes")

for i, data := range partData {
    log.Printf("写入分块 %d/%d 字节数: %d", i+1, len(partData), len(data))
    _, err := w.Write(data)
    if err != nil {
        http.Error(w, fmt.Sprintf("写入响应失败（分块 %d）: %v", i, err), http.StatusInternalServerError)
        return
    }
    flusher.Flush()  // 立即发送到客户端
}
```

**内存使用问题**:
- 当前实现：所有分块加载到内存再输出
- 问题：大文件可能导致 OOM（内存溢出）
- 理想实现：逐个下载并立即发送

```go
// 理想实现（伪代码）
for _, fid := range blobFileIDs {
    chunk := downloadChunk(fid)  // 下载单个分块
    w.Write(chunk)              // 立即写入
    flusher.Flush()             // 立即发送
    // 不需要保存到 partData 数组
}
```

### Bot消息处理器

**代码位置**: `main()` 函数 142-214行

**消息处理循环**:
```go
u := tgbotapi.NewUpdate(0)
u.Timeout = 60  // 长轮询60秒
updates := bot.GetUpdatesChan(u)

for update := range updates {
    // 过滤条件1: 必须有消息且是回复消息
    if update.Message == nil || update.Message.ReplyToMessage == nil {
        continue
    }
    
    // 过滤条件2: 只允许指定用户
    if update.Message.From.ID != chatID {
        bot.Send(tgbotapi.NewMessage(update.Message.From.ID, "您无权限使用此机器人"))
        continue
    }
    
    // 过滤条件3: 私聊且命令是get
    msgText := strings.TrimSpace(update.Message.Text)
    if update.Message.Chat.IsPrivate() && (msgText == "get" || msgText == "/get") {
        handleGetCommand(update)
    }
}
```

**文件类型提取逻辑**:
```go
replyToMessage := msg.ReplyToMessage

switch {
case replyToMessage.Document != nil && replyToMessage.Document.FileID != "":
    fileID = replyToMessage.Document.FileID
    fileName = replyToMessage.Document.FileName
case replyToMessage.Video != nil && replyToMessage.Video.FileID != "":
    fileID = replyToMessage.Video.FileID
    fileName = replyToMessage.Video.FileName
case replyToMessage.Audio != nil && replyToMessage.Audio.FileID != "":
    fileID = replyToMessage.Audio.FileID
    fileName = replyToMessage.Audio.FileName
case replyToMessage.Animation != nil && replyToMessage.Animation.FileID != "":
    fileID = replyToMessage.Animation.FileID
    fileName = replyToMessage.Animation.FileName
case replyToMessage.Sticker != nil && replyToMessage.Sticker.FileID != "":
    fileID = replyToMessage.Sticker.FileID
    fileName = replyToMessage.Sticker.Emoji  // 特殊：使用Emoji作为文件名
}
```

**链接生成**:
```go
if fileName == "fileAll.txt" {
    downloadURL = fmt.Sprintf("%s/d?file_id=%s", 
        strings.TrimRight(baseURL, "/"), fileID)
} else {
    downloadURL = fmt.Sprintf("%s/d?file_id=%s&filename=%s",
        strings.TrimRight(baseURL, "/"), fileID, url.QueryEscape(fileName))
}
```

**关键想法**:
- 通过 Caption 或文件名识别 fileAll.txt
- 小文件：URL 带 filename 参数
- 大文件：URL 不带 filename 参数（识别为 fileAll.txt 模式）

## 工具函数分析

### getScheme() - 协议检测

**函数实现**:
```go
func getScheme(r *http.Request) string {
    // 优先使用反向代理头部判断协议
    if proto := r.Header.Get("X-Forwarded-Proto"); proto != "" {
        return proto
    }
    if r.TLS != nil {
        return "https"
    }
    return "http"
}
```

**使用场景**:
- 生成下载链接时确定协议
- 支持反向代理（Nginx）后的 HTTPS
- 自动检测 TLS 连接

**示例**: 
```
Nginx配置:
proxy_set_header X-Forwarded-Proto $scheme;

结果:
当用户访问 https://example.com 时
getScheme() 返回 "https"
下载链接: https://example.com/d?file_id=xxx
```

### GetMaxConcurrency() - 最大并发计算

**函数实现**:
```go
func GetMaxConcurrency() int {
    numCPU := runtime.NumCPU()
    defaultConcurrency := numCPU
    
    goos := runtime.GOOS
    switch goos {
    case "linux":
        // 读取系统线程限制
        if data, err := os.ReadFile("/proc/sys/kernel/threads-max"); err == nil {
            if val, err := strconv.Atoi(strings.TrimSpace(string(data))); err == nil && val > 0 {
                return min(defaultConcurrency, val/2)
            }
        }
        
        // 读取 ulimit -u
        if data, err := os.ReadFile("/proc/self/limits"); err == nil {
            // 解析 max user processes
        }
    case "windows", "darwin":
        return min(defaultConcurrency, 2048)
    }
    
    return defaultConcurrency
}
```

**问题**: 
- 函数实现但未使用（硬编码为 4）
- 可作为优化点：
  ```go
  threadNumbers = GetMaxConcurrency()  // 动态调整
  ```

## 性能瓶颈分析

### 上传性能瓶颈

**CPU瓶颈**:
- 文件分块：几乎没有 CPU 消耗
- JSON编码：极小
- **结论**: CPU 不是瓶颈

**内存瓶颈**:
```go
buf := make([]byte, chunkSize)  // 20MB 缓冲区
partData := make([][]byte, len(blobFileIDs))  // 大文件重组时
```
- 峰值内存: 20MB × 4线程 = 80MB
- 对于现代服务器无压力
- **结论**: 内存不是主要瓶颈

**网络瓶颈**:
1. **用户上传带宽**: 如果用户上传慢，影响整体速度
2. **Telegram API 限速**: 
   - Bot API 限制: 20-30 请求/秒
   - 实际上可能更严格
3. **Telegram 上传带宽**: 相对稳定
4. **代理延迟**: 如果使用代理，增加往返时间

**关键公式**:
```
上传时间 = max(
    用户上传时间,
    Telegram API 限速 × 分块数,
    Telegram 上传带宽 × 文件大小
)
```

### 下载性能瓶颈

**顺序下载模式**:
```
下载时间 = (
    下载 fileAll.txt 时间 +
    max(所有分块的 Telegram 下载时间) +  // 并行下载
    重组和发送时间
)
```

**内存占用问题**:
```go
// 当前实现：全部加载到内存
partData := make([][]byte, len(blobFileIDs))  // 大文件风险

// 优化建议：流式处理
for _, fid := range blobFileIDs {
    chunkData := downloadChunk(fid)
    w.Write(chunkData)  // 立即发送
    flusher.Flush()
}
```

## 安全性分析

### 攻击面识别

1. **密码暴力破解**:
   ```go
   // 当前实现：直接验证
   if r.FormValue("pwd") != accessPwd {
       http.Error(w, "密码错误", http.StatusUnauthorized)
   }
   
   // 建议：增加速率限制
   if rateLimitExceeded(r.RemoteAddr) {
       http.Error(w, "Too Many Requests", http.StatusTooManyRequests)
   }
   ```

2. **Telegram API 滥用**:
   - 大量上传请求
   - 大量下载请求
   - **缓解**: 已有限制并发为 4

3. **文件系统攻击**:
   - **路径遍历**: `filepath.Join(tmpDir, "blob_0")` 安全
   - **临时文件**: `defer os.RemoveAll()` 确保清理
   - **符号链接**: `tgbotapi.FilePath` 不支持符号链接

4. **DoS 攻击**:
   - **大文件上传**: `r.ContentLength` 无限制
   - **大量并发连接**: HTTP 服务器无限制
   - **缓解建议**: 
     ```go
     // 在 handleUpload 开头添加
     if r.ContentLength > 100*1024*1024*1024 {  // 100GB限制
         http.Error(w, "文件过大", http.StatusRequestEntityTooLarge)
         return
     }
     ```

### 权限控制矩阵

| 操作 | 需要密码 | 需要 Telegram 权限 | 限制 |
|------|----------|-------------------|------|
| 访问登录页 | 否 | 否 | 无 |
| 验证密码 | 是 | 否 | 无 |
| 上传文件 | 是 | 否 | 4并发 |
| 下载文件 | 否 | 否 | 无 |
| Bot /get 命令 | 否 | 是（指定 chatID） | 无 |

**漏洞**: 下载不需要密码验证，任何人拿到链接都可以下载

## 代码质量分析

### 优点

1. **单文件设计**: 
   - 易于部署和维护
   - 依赖少，编译简单
   
2. **良好的错误处理**:
   - 每个 API 调用都有错误检查
   - 错误信息包含上下文
   
3. **资源清理**:
   - 大量使用 defer
   - 确保临时文件删除
   
4. **并发控制**:
   - 信号量模式防止过载
   - WaitGroup 等待完成

### 改进建议

1. **代码复用**:
   ```go
   // 重复代码：下载文件片段
   // handleDownload 和 Bot 消息处理器都有
   
   // 建议抽离为函数
   func downloadFromTelegram(fileID string) ([]byte, error) {
       tgFile, err := bot.GetFile(tgbotapi.FileConfig{FileID: fileID})
       // ... 下载逻辑
   }
   ```

2. **常量定义**:
   ```go
   // 当前：硬编码
   const chunkSize = 20 * 1024 * 1024
   threadNumbers = 4
   
   // 建议：可配置
   var (
       chunkSize = int64(20 * 1024 * 1024)
       maxThreads = 4
   )
   ```

3. **日志级别**:
   ```go
   // 当前：只有 log.Println
   // 建议：分级日志
   log.Infof("用户上传文件: %s", filename)
   log.Errorf("上传到Telegram失败: %v", err)
   log.Debugf("分块 %d 上传成功: %s", index, fileID)
   ```

4. **配置验证**: 
   ```go
   // 当前：只检查空值
   // 建议：更严格的验证
   func validateConfig() error {
       if len(accessPwd) < 8 {
           return errors.New("密码长度至少8位")
       }
       if !strings.HasPrefix(baseURL, "http") {
           return errors.New("BASE_URL必须以http或https开头")
       }
       return nil
   }
   ```

## 测试建议

### 单元测试

```go
func TestFileAllTxtParse(t *testing.T) {
    content := "test.txt\nfile_id_1\nfile_id_2\n"
    filename, fileIDs := parseFileAll(content)
    
    if filename != "test.txt" {
        t.Errorf("解析文件名失败")
    }
    if len(fileIDs) != 2 {
        t.Errorf("解析file_id数量失败")
    }
}

func TestChunkSizeCalculation(t *testing.T) {
    tests := []struct {
        fileSize int64
        expectedChunks int
    }{
        {10 * 1024 * 1024, 1},      // 10MB
        {20 * 1024 * 1024, 1},      // 20MB
        {21 * 1024 * 1024, 2},      // 21MB
        {60 * 1024 * 1024, 3},      // 60MB
    }
    
    for _, tt := range tests {
        chunks := calculateChunks(tt.fileSize)
        if chunks != tt.expectedChunks {
            t.Errorf("文件大小 %d: 期望 %d 个分块，实际 %d", 
                tt.fileSize, tt.expectedChunks, chunks)
        }
    }
}
```

### 集成测试

```bash
# 测试小文件上传
curl -X POST http://localhost:8080/upload \
  -F "pwd=test123" \
  -F "file=@small.txt"

# 测试大文件上传
curl -X POST http://localhost:8080/upload \
  -F "pwd=test123" \
  -F "file=@large.iso"

# 测试小文件下载
curl "http://localhost:8080/d?file_id=xxx&filename=test.txt" -o test.txt

# 测试大文件下载
curl "http://localhost:8080/d?file_id=yyy" -o large.iso

# 测试Bot命令
curl -X POST "https://api.telegram.org/bot<token>/sendMessage" \
  -d "chat_id=<chat_id>&text=/get&reply_to_message_id=<msg_id>"
```

### 性能测试

```go
func BenchmarkUpload(b *testing.B) {
    // 准备测试文件
    file, _ := os.Open("test.bin")
    defer file.Close()
    
    b.ResetTimer()
    for i := 0; i < b.N; i++ {
        // 模拟上传请求
        handleUpload(httptest.NewRecorder(), 
            httptest.NewRequest("POST", "/upload", file))
    }
}

func BenchmarkDownload(b *testing.B) {
    b.ResetTimer()
    for i := 0; i < b.N; i++ {
        // 模拟下载请求
        handleDownload(httptest.NewRecorder(), 
            httptest.NewRequest("GET", "/d?file_id=xxx", nil))
    }
}
```

## 总结

tg-disk 的核心代码质量较高，实现了：

1. ✅ 简洁的单文件架构
2. ✅ 鲁棒的错误处理
3. ✅ 合理的并发控制
4. ✅ 自动资源清理
5. ✅ 流式传输优化

**主要改进方向**:
- 增加速率限制和访问控制
- 优化大文件下载的内存使用
- 添加完整的测试套件
- 实现动态配置和可观测性

代码行数少但功能完整，体现了 Go 语言的高效率和简洁性。