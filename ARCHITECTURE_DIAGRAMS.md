# tg-disk 架构图和数据流图

## 系统架构图

```mermaid
graph TB
    subgraph 用户层
        WebUI[Web浏览器]
        TelegramClient[Telegram客户端]
    end

    subgraph tg-disk服务
        subgraph HTTP服务器
            VerifyAPI[/verify - 密码验证/]
            UploadAPI[/upload - 文件上传/]
            DownloadAPI[/d - 文件下载/]
            StaticFiles[静态文件服务]
        end
        
        subgraph Telegram Bot
            BotClient[Bot API客户端]
            MessageHandler[消息处理器]
            GetCommand[/get命令/]
        end
        
        subgraph 业务逻辑
            ChunkManager[分块管理器]
            FileAssembler[文件重组器]
            MetaManager[元数据管理器]
        end
        
        subgraph 工具模块
            ProxyClient[代理HTTP客户端]
            TempStorage[临时文件存储]
        end
    end

    subgraph Telegram平台
        TGAPI[Telegram Bot API]
        TGCDN[Telegram CDN]
        Chat[目标聊天/用户]
    end

    WebUI --> VerifyAPI
    WebUI --> UploadAPI
    WebUI --> DownloadAPI
    WebUI --> StaticFiles
    
    TelegramClient --> GetCommand
    
    VerifyAPI --> BotClient
    UploadAPI --> ChunkManager
    UploadAPI --> TempStorage
    UploadAPI --> MetaManager
    DownloadAPI --> FileAssembler
    DownloadAPI --> MetaManager
    
    GetCommand --> MessageHandler
    MessageHandler --> BotClient
    
    ChunkManager --> BotClient
    FileAssembler --> BotClient
    MetaManager --> TempStorage
    
    BotClient --> ProxyClient
    BotClient --> TGAPI
    ProxyClient --> TGAPI
    TGAPI --> TGCDN
    TGAPI --> Chat
    
    TempStorage --> TGCDN
```

## 文件上传流程图

### 小文件上传流程

```mermaid
flowchart TD
    Start[开始上传] --> Auth{验证密码}
    Auth -->|失败| Error401[返回401错误]
    Auth -->|成功| CheckSize{检查文件大小}
    
    CheckSize -->|≤20MB| CreateTemp[创建临时文件]
    CreateTemp --> CopyFile[io.Copy 复制内容]
    CopyFile --> SendTG[发送到Telegram]
    
    SendTG --> GetFileID{获取file_id}
    GetFileID -->|Document| SaveDocID[保存 Document.FileID]
    GetFileID -->|Video| SaveVideoID[保存 Video.FileID]
    GetFileID -->|Audio| SaveAudioID[保存 Audio.FileID]
    
    SaveDocID --> GenURL[生成下载URL]
    SaveVideoID --> GenURL
    SaveAudioID --> GenURL
    
    GenURL --> Cleanup[清理临时文件]
    Cleanup --> ReturnJSON[返回JSON结果]
    ReturnJSON --> End[结束]
    Error401 --> End
```

### 大文件上传流程

```mermaid
flowchart TD
    Start[开始上传] --> Auth{验证密码}
    Auth -->|失败| Error401[返回401错误]
    Auth -->|成功| CreateTempDir[创建临时目录]
    
    CreateTempDir --> ReadChunk[读取20MB分块]
    ReadChunk --> WriteBlob[写入 blob_i 文件]
    WriteBlob --> MoreChunks{还有数据?}
    
    MoreChunks -->|是| ReadChunk
    MoreChunks -->|否| StartParallel[开始并行上传]
    
    StartParallel --> LaunchGoroutine[启动Goroutine]
    LaunchGoroutine --> AcquireSem{获取信号量}
    AcquireSem -->|阻塞| UploadBlob[上传分块到TG]
    UploadBlob --> SaveResult[保存file_id到结果]
    SaveResult --> ReleaseSem[释放信号量]
    ReleaseSem --> GoroutineDone[Goroutine完成]
    
    LaunchGoroutine --> WaitAll[等待所有完成]
    GoroutineDone --> WaitAll
    
    WaitAll --> CheckErrors{检查错误}
    CheckErrors -->|有错误| Error500[返回500错误]
    CheckErrors -->|全部成功| BuildMeta[构建fileAll.txt]
    
    BuildMeta --> WriteMetaFile[写入元数据文件]
    WriteMetaFile --> UploadMeta[上传fileAll.txt]
    UploadMeta --> GetMetaID{获取file_id}
    GetMetaID --> GenURL[生成下载URL]
    
    GenURL --> Cleanup[清理临时目录]
    Cleanup --> ReturnJSON[返回JSON结果]
    ReturnJSON --> End[结束]
    Error401 --> End
    Error500 --> Cleanup
```

## 文件下载流程图

### 小文件下载流程

```mermaid
flowchart TD
    Start[客户端请求] --> ParseParams[解析file_id和filename]
    ParseParams --> CheckFilename{filename存在?}
    
    CheckFilename -->|是| GetFileInfo[bot.GetFile获取文件信息]
    GetFileInfo --> BuildURL[构造TG CDN URL]
    BuildURL --> DownloadFile[HTTP GET下载]
    
    DownloadFile --> DetectMIME{检测MIME类型}
    DetectMIME -->|已知类型| SetMIME[设置Content-Type]
    DetectMIME -->|未知类型| DefaultBin[application/octet-stream]
    
    SetMIME --> CheckPreview{是否可预览?}
    DefaultBin --> CheckPreview
    
    CheckPreview -->|是| StreamDirect[直接流式传输]
    CheckPreview -->|否| SetDownload[设置Content-Disposition]
    SetDownload --> StreamDirect
    
    StreamDirect --> End[结束]
    CheckFilename -->|否| LargeFileFlow[进入大文件流程]
```

### 大文件下载流程

```mermaid
flowchart TD
    Start[客户端请求] --> ParseParams[解析file_id]
    ParseParams --> DownloadMeta[下载fileAll.txt]
    
    DownloadMeta --> ParseMeta{解析元数据}
    ParseMeta -->|失败| Error400[返回400错误]
    ParseMeta -->|成功| ExtractInfo[提取文件名和file_id列表]
    
    ExtractInfo --> SetHeaders[设置响应头]
    SetHeaders --> StartParallel[启动并行下载]
    
    StartParallel --> LaunchGoroutine[启动Goroutine]
    LaunchGoroutine --> AcquireSem{获取信号量}
    AcquireSem -->|阻塞| DownloadBlob[下载分块]
    DownloadBlob --> SaveToArray[保存到partData数组]
    SaveToArray --> ReleaseSem[释放信号量]
    ReleaseSem --> GoroutineDone[Goroutine完成]
    
    LaunchGoroutine --> WaitAll[等待所有完成]
    GoroutineDone --> WaitAll
    
    WaitAll --> CheckErrors{检查错误}
    CheckErrors -->|有错误| Error500[返回500错误]
    CheckErrors -->|全部成功| StreamResponse[逐块写入响应]
    
    StreamResponse --> LoopChunks[遍历partData]
    LoopChunks --> WriteChunk[写入分块数据]
    WriteChunk --> FlushChunk[Flush刷新]
    FlushChunk --> MoreChunks{还有分块?}
    
    MoreChunks -->|是| LoopChunks
    MoreChunks -->|否| End[结束]
    Error400 --> End
    Error500 --> End
```

## 并发控制机制

### 上传并发控制

```mermaid
graph LR
    subgraph 上传队列
        Task1[分块1]
        Task2[分块2]
        Task3[分块3]
        Task4[分块4]
        Task5[分块5]
        Task6[分块6]
    end
    
    subgraph 信号量池
        Sem1[(信号量1)]
        Sem2[(信号量2)]
        Sem3[(信号量3)]
        Sem4[(信号量4)]
    end
    
    subgraph Worker线程
        Worker1[Worker 1]
        Worker2[Worker 2]
        Worker3[Worker 3]
        Worker4[Worker 4]
    end
    
    Task1 --> Sem1
    Task2 --> Sem2
    Task3 --> Sem3
    
    Sem1 --> Worker1
    Sem2 --> Worker2
    Sem3 --> Worker3
    
    Worker1 -.待完成.-> Sem1
    Task4 --> Sem1
    Task5 --> Sem2
    Task6 --> Sem3
```

### 下载并发控制

```mermaid
sequenceDiagram
    participant Main as 主线程
    participant Sem as 信号量(4槽位)
    participant W1 as Worker 1
    participant W2 as Worker 2
    participant W3 as Worker 3
    participant W4 as Worker 4
    
    Main->>Sem: 请求槽位(阻塞)
    Sem-->>Main: 分配槽位1
    Main->>W1: 启动Goroutine下载分块0
    
    Main->>Sem: 请求槽位(阻塞)
    Sem-->>Main: 分配槽位2
    Main->>W2: 启动Goroutine下载分块1
    
    Main->>Sem: 请求槽位(阻塞)
    Sem-->>Main: 分配槽位3
    Main->>W3: 启动Goroutine下载分块2
    
    Main->>Sem: 请求槽位(阻塞)
    Sem-->>Main: 分配槽位4
    Main->>W4: 启动Goroutine下载分块3
    
    Main->>Sem: 请求槽位(阻塞)
    Note over Main,Sem: 等待槽位释放...
    
    W1->>Sem: 释放槽位1
    Sem-->>Main: 分配槽位1
    Main->>W1: 启动Goroutine下载分块4
    
    Main->>Main: WaitGroup等待所有完成
```

## 数据流图

### 上传数据流

```mermaid
graph LR
    subgraph 客户端
        File[用户文件]
        Pwd[访问密码]
    end
    
    subgraph tg-disk服务器
        HTTP[HTTP处理器]
        Temp[临时文件]
        Semaphore[信号量]
        Goroutines[Goroutine池]
    end
    
    subgraph Telegram
        TGAPI[Bot API]
        CDN[Telegram CDN]
        Chat[目标聊天]
    end
    
    File -->|multipart/form-data| HTTP
    Pwd -->|表单字段| HTTP
    
    HTTP -->|chunk| Temp
    HTTP -->|启动| Goroutines
    
    Goroutines -->|请求| Semaphore
    Semaphore -->|允许| Goroutines
    
    Goroutines -->|file_path| TGAPI
    TGAPI -->|存储| CDN
    TGAPI -->|消息| Chat
    
    TGAPI -->|file_id| HTTP
    HTTP -->|JSON| Client
```

### 下载数据流

```mermaid
graph LR
    subgraph 客户端
        Request[下载请求]
    end
    
    subgraph tg-disk服务器
        HTTP[HTTP处理器]
        Parser[元数据解析器]
        Downloader[Goroutine下载器]
        Assembler[数据重组器]
    end
    
    subgraph Telegram
        TGAPI[Bot API]
        CDN[Telegram CDN]
    end
    
    Request -->|file_id| HTTP
    
    HTTP -->|获取fileAll.txt| TGAPI
    TGAPI -->|下载| CDN
    CDN -->|元数据| Parser
    
    Parser -->|file_id列表| Downloader
    
    Downloader -->|并行请求| TGAPI
    TGAPI -->|分块数据| CDN
    CDN -->|blob_i| Downloader
    
    Downloader -->|partData[]| Assembler
    Assembler -->|顺序写入| HTTP
    HTTP -->|重组文件| Client
```

## 文件组织结构

### 大文件存储结构

```
Telegram Chat (用户对话)
│
├── fileAll.txt (元数据文件)
│   ├── Caption: "ubuntu-22.04.iso"
│   ├── FileID: "AQADBAADfjE..."
│   └── Content:
│       "ubuntu-22.04.iso\n"
│       "AQADBAADfjEAAs9m...\n"
│       "AQADBAADfjEAAs9m...\n"
│       "AQADBAADfjEAAs9m...\n"
│
├── blob_0 (第1个分块)
│   ├── Caption: "blob"
│   └── FileID: "AQADBAADfjEAAs9m..."
│
├── blob_1 (第2个分块)
│   ├── Caption: "blob"
│   └── FileID: "AQADBAADfjEAAs9m..."
│
└── blob_n (第n个分块)
    ├── Caption: "blob"
    └── FileID: "AQADBAADfjEAAs9m..."
```

### 与下载URL的对应关系

```
文件: ubuntu-22.04.iso (3GB)
├─ fileAll.txt file_id: F1
├─ blob_0 file_id: B0
├─ blob_1 file_id: B1
├─ blob_2 file_id: B2
└─ ...

下载链接:
https://tg-disk.example.com/d?file_id=F1
         ↑
         └── 只有file_id参数，无filename参数
         
服务器处理:
1. 检测到无filename参数
2. 下载file_id=F1的内容
3. 解析为fileAll.txt格式
4. 提取文件名: ubuntu-22.04.iso
5. 并行下载B0, B1, B2, ...
6. 按顺序重组为完整文件
7. 返回给客户端
```

### 小文件存储结构

```
Telegram Chat (用户对话)
│
└── test.jpg (小文件)
    ├── Caption: "test.jpg"
    └── FileID: "AQADBAADfjEAAs9m..."

下载链接:
https://tg-disk.example.com/d?file_id=X1&filename=test.jpg
         ↑                              ↑
         └── file_id参数                  └── filename参数
         
服务器处理:
1. 检测到filename参数存在
2. 直接使用file_id=X1下载
3. 根据filename设置Content-Type
4. 流式返回文件内容
```

## 错误处理流

### 上传错误处理

```mermaid
stateDiagram-v2
    [*] --> Uploading: 用户上传文件
    
    Uploading --> CheckAuth: 验证密码
    CheckAuth --> AuthFailed: 密码错误
    AuthFailed --> [*]: 返回401
    
    CheckAuth --> AuthSuccess: 密码正确
    AuthSuccess --> ReadFile: 读取文件
    
    ReadFile --> ReadError: 读取失败
    ReadError --> [*]: 返回500
    
    ReadFile --> ReadSuccess: 读取成功
    ReadSuccess --> CreateTemp: 创建临时文件
    
    CreateTemp --> TempError: 创建失败
    TempError --> [*]: 返回500
    
    CreateTemp --> TempSuccess: 创建成功
    TempSuccess --> WriteChunks
    
    WriteChunks --> WriteError: 写入失败
    WriteError --> Cleanup: 清理临时文件
    Cleanup --> [*]: 返回500
    
    WriteChunks --> WriteSuccess: 写入成功
    WriteSuccess --> UploadChunks: 上传分块
    
    UploadChunks --> UploadError: 部分上传失败
    UploadError --> Cleanup: 清理临时文件
    Cleanup --> [*]: 返回500
    
    UploadChunks --> UploadSuccess: 全部成功
    UploadSuccess --> BuildMeta: 构建fileAll.txt
    
    BuildMeta --> MetaError: 写入失败
    MetaError --> Cleanup: 清理临时文件
    Cleanup --> [*]: 返回500
    
    BuildMeta --> MetaSuccess: 写入成功
    MetaSuccess --> UploadMeta: 上传元数据
    
    UploadMeta --> MetaUploadError: 上传失败
    MetaUploadError --> Cleanup: 清理临时文件
    Cleanup --> [*]: 返回500
    
    UploadMeta --> Success: 全部完成
    Success --> Cleanup: 清理临时文件
    Cleanup --> [*]: 返回200
```

## 部署架构

### 单机部署

```mermaid
graph TB
    subgraph Internet
        Users[用户浏览器]
        Telegram[Telegram API]
    end
    
    subgraph 服务器
        Nginx[Nginx反向代理]
        TGDisk[tg-disk服务]
        Env[.env配置文件]
    end
    
    Users -->|HTTPS| Nginx
    Nginx -->|HTTP| TGDisk
    TGDisk -->|读取| Env
    TGDisk -->|Bot API| Telegram
    
    style Nginx fill:#4CAF50
    style TGDisk fill:#2196F3
    style Telegram fill:#FF9800
```

### Docker部署

```mermaid
graph TB
    subgraph Docker
        Container[容器层]
        
        subgraph 容器内部
            App[tg-disk二进制]
            InternalEnv[/.env文件]
        end
    end
    
    subgraph 宿主机
        HostEnv[.env配置文件]
        DockerCmd[docker-compose up]
    end
    
    subgraph 外部服务
        Nginx[Nginx反向代理]
        Telegram[Telegram API]
    end
    
    DockerCmd -->|启动| Container
    HostEnv -->|卷挂载映射| InternalEnv
    App -->|读取| InternalEnv
    
    Nginx -->|转发| App
    App -->|Bot API| Telegram
    
    style Nginx fill:#4CAF50
    style App fill:#2196F3
    style Telegram fill:#FF9800
```

### 完整生产环境

```mermaid
graph TB
    subgraph 用户访问层
        UserPC[PC浏览器]
        UserMobile[手机浏览器]
        TelegramBot[Telegram Bot命令]
    end
    
    subgraph 负载均衡层
        CDN[CloudFlare CDN]
        LB[负载均衡器]
    end
    
    subgraph 应用服务层
        App1[tg-disk实例1]
        App2[tg-disk实例2]
        App3[tg-disk实例3]
    end
    
    subgraph 配置和存储
        Config[共享配置文件]
    end
    
    subgraph Telegram云端
        TGAPI[Bot API]
        TGCDN[文件存储CDN]
        Chat[目标聊天]
    end
    
    UserPC -->|HTTPS| CDN
    UserMobile -->|HTTPS| CDN
    TelegramBot -->|消息| TGAPI
    
    CDN -->|转发| LB
    LB -->|分发| App1
    LB -->|分发| App2
    LB -->|分发| App3
    
    App1 -->|读取| Config
    App2 -->|读取| Config
    App3 -->|读取| Config
    
    App1 -->|上传/下载| TGAPI
    App2 -->|上传/下载| TGAPI
    App3 -->|上传/下载| TGAPI
    TGAPI -->|存储| TGCDN
    TGAPI -->|消息| Chat
    
    style CDN fill:#FF9800
    style LB fill:#4CAF50
    style App1 fill:#2196F3
    style App2 fill:#2196F3
    style App3 fill:#2196F3
    style TGCDN fill:#FF9800
```

## 性能关键路径

### 上传性能瓶颈

```mermaid
graph LR
    subgraph 上传流程
        A[客户端上传] --> B[分块写入磁盘]
        B --> C[并行上传到TG]
        C --> D[等待TG响应]
        D --> E[合并元数据]
        E --> F[上传fileAll.txt]
    end
    
    subgraph 性能指标
        P1[网络上传速度]
        P2[磁盘IO速度]
        P3[Telegram API限速]
        P4[网络延迟]
        P5[元数据处理]
        P6[最后一次上传]
    end
    
    A -->|影响| P1
    B -->|影响| P2
    C -->|影响| P3
    D -->|影响| P4
    E -->|影响| P5
    F -->|影响| P6
    
    style P3 fill:#F44336
    style P4 fill:#FF9800
```

### 下载性能瓶颈

```mermaid
graph LR
    subgraph 下载流程
        A[客户端请求] --> B[下载fileAll.txt]
        B --> C[解析元数据]
        C --> D[并行下载分块]
        D --> E[重组数据]
        E --> F[返回客户端]
    end
    
    subgraph 性能指标
        P1[首次请求延迟]
        P2[元数据下载]
        P3[CPU解析]
        P4[Telegram CDN带宽]
        P5[内存重组速度]
        P6[网络输出带宽]
    end
    
    A -->|影响| P1
    B -->|影响| P2
    C -->|影响| P3
    D -->|影响| P4
    E -->|影响| P5
    F -->|影响| P6
    
    style P4 fill:#F44336
    style P5 fill:#FF9800
```

这些架构图和数据流图全面展示了 tg-disk 的工作原理、数据流向、并发控制机制以及性能瓶颈分析，有助于深入理解系统的内部机制。