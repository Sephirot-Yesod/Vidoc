# Vidoc 部署配置指南

## 目录

1. [本地开发环境](#1-本地开发环境)
2. [阿里云基础配置](#2-阿里云基础配置)
3. [OSS 对象存储](#3-oss-对象存储)
4. [STS 临时凭证（客户端直传）](#4-sts-临时凭证客户端直传)
5. [智能语音交互（ASR 语音识别）](#5-智能语音交互asr-语音识别)
6. [短信服务（手机登录）](#6-短信服务手机登录)
7. [微信支付](#7-微信支付)
8. [支付宝](#8-支付宝)
9. [微信开放平台（社交登录）](#9-微信开放平台社交登录)
10. [生产环境部署](#10-生产环境部署)

---

## 1. 本地开发环境

### 前置要求

| 工具 | 版本要求 | 安装方式 |
|------|---------|---------|
| Docker Desktop | 最新版 | `brew install --cask docker` |
| Xcode | 15.0+ | Mac App Store |
| XcodeGen | 最新版 | `brew install xcodegen` |
| Python | 3.12+（仅本地调试用） | `brew install python@3.12` |

### 启动后端

```bash
# 1. 进入后端目录
cd backend

# 2. 复制环境变量模板
cp .env.example .env

# 3. 编辑 .env，填入各项配置（参见下文）
open .env

# 4. 启动所有服务（API + Celery + PostgreSQL + Redis）
docker compose up -d

# 5. 验证运行状态
docker compose ps              # 所有容器应为 Running/Healthy
curl http://localhost:8000/health   # 应返回 {"status":"ok"}

# 6. 查看 API 文档
open http://localhost:8000/docs
```

### 启动 macOS 应用

```bash
# 1. 进入应用目录
cd VidocApp

# 2. 生成 Xcode 项目
xcodegen generate

# 3. 打开项目
open VidocApp.xcodeproj

# 4. 在 Xcode 中按 Cmd+R 运行
```

### 常用命令

| 操作 | 命令 |
|------|------|
| 启动所有服务 | `docker compose up -d` |
| 停止所有服务 | `docker compose down` |
| 查看 API 日志 | `docker compose logs -f api` |
| 查看 Worker 日志 | `docker compose logs -f celery_worker` |
| 进入数据库 | `docker compose exec postgres psql -U vidoc` |
| 清除所有数据 | `docker compose down -v` |
| 重新构建 | `docker compose up -d --build` |

---

## 2. 阿里云基础配置

### 2.1 注册阿里云账号

前往 https://www.aliyun.com/ 注册账号并完成实名认证。

### 2.2 创建 RAM 子用户

> 建议使用 RAM 子用户的 AccessKey，不要使用主账号 AccessKey。

1. 登录阿里云控制台
2. 进入 **RAM 访问控制** > **用户** > **创建用户**
3. 勾选 **OpenAPI 调用访问**
4. 创建后保存 AccessKey ID 和 AccessKey Secret
5. 给该用户授权以下策略：
   - `AliyunOSSFullAccess`（OSS 完全权限）
   - `AliyunSTSAssumeRoleAccess`（STS 角色扮演）
   - `AliyunNLSFullAccess`（语音交互权限）
   - `AliyunDysmsFullAccess`（短信服务权限）

### 2.3 填写 .env

```bash
ALIYUN_ACCESS_KEY_ID=你的AccessKeyID
ALIYUN_ACCESS_KEY_SECRET=你的AccessKeySecret
```

---

## 3. OSS 对象存储

OSS 用于存储用户上传的视频文件、ASR 提取的音频文件、以及导出的成品文件。

### 3.1 创建 Bucket

1. 进入 **OSS 管理控制台** > **Bucket 列表** > **创建 Bucket**
2. 配置如下：
   - **Bucket 名称**：`vidoc-media`（可自定义）
   - **地域**：`华东2（上海）`（推荐，和 ASR 服务同地域）
   - **存储类型**：标准存储
   - **读写权限**：私有
3. 创建完成

### 3.2 配置跨域（CORS）

在 Bucket > **数据安全** > **跨域设置** 中添加规则：

| 字段 | 值 |
|------|---|
| 来源 | `*` |
| 允许 Methods | `GET, POST, PUT, HEAD` |
| 允许 Headers | `*` |
| 暴露 Headers | `ETag, x-oss-request-id` |

### 3.3 填写 .env

```bash
ALIYUN_OSS_BUCKET=vidoc-media
ALIYUN_OSS_REGION=cn-shanghai
ALIYUN_OSS_ENDPOINT=https://oss-cn-shanghai.aliyuncs.com
```

---

## 4. STS 临时凭证（客户端直传）

STS 用于给 macOS 客户端签发临时 OSS 上传凭证，避免在客户端暴露主密钥。

### 4.1 创建 RAM 角色

1. 进入 **RAM 访问控制** > **角色** > **创建角色**
2. 选择 **阿里云账号** 类型
3. 角色名称：`vidoc-oss-upload`
4. 创建完成后，记录角色的 **ARN**（格式：`acs:ram::<账号ID>:role/vidoc-oss-upload`）

### 4.2 授权角色

给角色添加自定义策略，限制只能写入指定 Bucket：

```json
{
  "Version": "1",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "oss:PutObject",
        "oss:InitiateMultipartUpload",
        "oss:UploadPart",
        "oss:CompleteMultipartUpload",
        "oss:AbortMultipartUpload"
      ],
      "Resource": [
        "acs:oss:*:*:vidoc-media/*"
      ]
    }
  ]
}
```

### 4.3 填写 .env

```bash
ALIYUN_STS_ROLE_ARN=acs:ram::你的账号ID:role/vidoc-oss-upload
ALIYUN_STS_DURATION_SECONDS=3600
```

---

## 5. 智能语音交互（ASR 语音识别）

ASR 是核心功能，负责将视频中的语音转为带时间戳的文字。

### 5.1 开通服务

1. 进入 **智能语音交互控制台**：https://nls-portal.console.aliyun.com/
2. 如果是首次使用，点击 **开通服务**
3. 进入 **项目管理** > **创建项目**
   - 项目名称：`Vidoc`
   - 功能选择：勾选 **录音文件识别**
4. 创建完成后，复制项目的 **AppKey**

### 5.2 确认功能配置

在项目详情中确认以下功能已开启：
- ✅ 录音文件识别
- ✅ 支持中文普通话
- ✅ 支持词级别时间戳（enable_words）
- ✅ 支持说话人分离（enable_diarization）

### 5.3 填写 .env

```bash
ALIYUN_ASR_APP_KEY=你的AppKey
```

### 5.4 验证

配置完成后，上传一个视频到 OSS，调用 `/api/media/process` 接口应能触发语音识别。
可在智能语音交互控制台的 **调用统计** 中查看请求是否成功。

---

## 6. 短信服务（手机登录）

> 如果暂时只使用邮箱登录，可以跳过此步骤。

### 6.1 开通短信服务

1. 进入 **短信服务控制台**：https://dysms.console.aliyun.com/
2. 开通服务

### 6.2 添加签名

进入 **国内消息** > **签名管理** > **添加签名**：
- 签名名称：`Vidoc`（与你的产品名一致）
- 签名来源：根据实际选择
- 审核通过需要 **1-3 个工作日**

### 6.3 添加模板

进入 **模板管理** > **添加模板**：
- 模板名称：`验证码`
- 模板内容：`您的验证码为${code}，有效期5分钟，请勿泄露。`
- 审核通过后记录 **模板CODE**

### 6.4 填写 .env

```bash
ALIYUN_SMS_SIGN_NAME=Vidoc
ALIYUN_SMS_TEMPLATE_CODE=SMS_XXXXXXX
```

---

## 7. 微信支付

> 用于会员订阅收费。开发初期可跳过，使用免费/邀请码试用模式。

### 7.1 申请商户号

1. 前往 **微信支付商户平台**：https://pay.weixin.qq.com/
2. 注册企业商户号（需要营业执照）
3. 审核周期：**1-2 周**

### 7.2 配置 API 密钥

1. 登录商户平台 > **账户中心** > **API安全**
2. 设置 APIv3 密钥
3. 申请 API 证书，下载 `apiclient_key.pem`
4. 记录证书序列号

### 7.3 关联 AppID

将商户号与你的微信开放平台应用 AppID 关联。

### 7.4 填写 .env

```bash
WECHAT_PAY_MCH_ID=你的商户号
WECHAT_PAY_API_KEY=你的APIv3密钥
WECHAT_PAY_APP_ID=你的微信AppID
WECHAT_PAY_CERT_SERIAL_NO=证书序列号
WECHAT_PAY_PRIVATE_KEY_PATH=/path/to/apiclient_key.pem
```

---

## 8. 支付宝

> 开发初期可跳过。

### 8.1 申请应用

1. 前往 **支付宝开放平台**：https://open.alipay.com/
2. 创建应用并提交审核
3. 生成 RSA 密钥对

### 8.2 填写 .env

```bash
ALIPAY_APP_ID=你的应用APPID
ALIPAY_PRIVATE_KEY=你的应用私钥
ALIPAY_PUBLIC_KEY=支付宝公钥
```

---

## 9. 微信开放平台（社交登录）

> 用于微信扫码登录。开发初期可只使用邮箱登录。

### 9.1 注册开放平台

1. 前往 **微信开放平台**：https://open.weixin.qq.com/
2. 注册开发者账号（需企业资质）
3. 创建 **网站应用** 或 **macOS 桌面应用**
4. 通过审核后获取 AppID 和 AppSecret

### 9.2 填写 .env

```bash
WECHAT_OAUTH_APP_ID=你的开放平台AppID
WECHAT_OAUTH_APP_SECRET=你的AppSecret
```

---

## 10. 生产环境部署

### 10.1 ICP 备案

在中国大陆运营网站/API 服务必须进行 ICP 备案。

1. 购买域名（如 `vidoc.cn`）
2. 通过阿里云 ICP 备案系统提交申请
3. 审核周期：**1-3 周**

### 10.2 云服务器

将 Docker Compose 中的本地服务替换为阿里云托管服务：

| 本地服务 | 生产替代 | 修改方式 |
|---------|---------|---------|
| Docker PostgreSQL | 阿里云 RDS PostgreSQL | 修改 `DATABASE_URL` |
| Docker Redis | 阿里云 Redis | 修改 `REDIS_URL` |
| 本地 uvicorn | ECS + SLB 负载均衡 | Docker 部署到 ECS |

只需修改 `.env` 中的连接字符串，代码无需改动。

### 10.3 完整 .env 示例

```bash
# === 基础配置 ===
SECRET_KEY=生成一个随机长字符串
DEBUG=false
JWT_SECRET_KEY=生成一个随机长字符串

# === 数据库（生产环境用 RDS）===
DATABASE_URL=postgresql+asyncpg://vidoc:密码@rm-xxx.pg.rds.aliyuncs.com:5432/vidoc
REDIS_URL=redis://:密码@r-xxx.redis.rds.aliyuncs.com:6379/0

# === 阿里云 ===
ALIYUN_ACCESS_KEY_ID=LTAI5tXXXXXX
ALIYUN_ACCESS_KEY_SECRET=XXXXXXXX
ALIYUN_OSS_BUCKET=vidoc-media
ALIYUN_OSS_REGION=cn-shanghai
ALIYUN_OSS_ENDPOINT=https://oss-cn-shanghai.aliyuncs.com
ALIYUN_ASR_APP_KEY=XXXXXXXX
ALIYUN_SMS_SIGN_NAME=Vidoc
ALIYUN_SMS_TEMPLATE_CODE=SMS_XXXXXXX
ALIYUN_STS_ROLE_ARN=acs:ram::1234567890:role/vidoc-oss-upload

# === 微信支付 ===
WECHAT_PAY_MCH_ID=1234567890
WECHAT_PAY_API_KEY=XXXXXXXX
WECHAT_PAY_APP_ID=wx1234567890
WECHAT_PAY_CERT_SERIAL_NO=XXXXXXXX
WECHAT_PAY_PRIVATE_KEY_PATH=/app/certs/apiclient_key.pem

# === 支付宝 ===
ALIPAY_APP_ID=2021XXXXXXXX
ALIPAY_PRIVATE_KEY=XXXXXXXX
ALIPAY_PUBLIC_KEY=XXXXXXXX

# === 微信登录 ===
WECHAT_OAUTH_APP_ID=wxXXXXXXXX
WECHAT_OAUTH_APP_SECRET=XXXXXXXX
```

---

## 配置优先级总结

| 优先级 | 配置项 | 用时 | 解锁功能 |
|--------|-------|------|---------|
| ⭐⭐⭐ | 阿里云账号 + AccessKey | 10分钟 | 所有云服务的基础 |
| ⭐⭐⭐ | OSS 创建 Bucket | 5分钟 | 视频上传和存储 |
| ⭐⭐⭐ | STS 角色配置 | 15分钟 | 客户端安全上传 |
| ⭐⭐⭐ | ASR AppKey | 10分钟 | 语音转文字（核心功能） |
| ⭐⭐ | 短信签名和模板 | 1-3天 | 手机号登录 |
| ⭐ | 微信支付商户号 | 1-2周 | 收费功能 |
| ⭐ | 支付宝应用 | 1-2周 | 收费功能 |
| ⭐ | 微信开放平台 | 1-2周 | 微信扫码登录 |
| ⭐ | ICP 备案 | 1-3周 | 正式上线 |

**最小可用配置：** 完成前4项（约40分钟），即可体验完整的「上传视频 → 语音识别 → 文本编辑 → 导出」核心流程。
