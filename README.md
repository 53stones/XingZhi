# 行智 XingZhi —— 户外探索与互助安全助手

行智是一款面向徒步、自驾、露营等户外场景的 Android App，结合专属户外知识库与 AI 助手，提供实时安全提醒、附近互助和智能答疑。

## 功能

- **首页安全态势**：自动定位，显示详细中文地址、经纬度、实时天气、风险等级与应对建议，支持日/夜主题切换。
- **一键求助**：首页 SOS 直接调起系统拨号盘拨打救援电话；支持管理紧急联系人。
- **附近互助**：高德地图展示当前位置 3 公里内的求助；可发布「急救 / 路线 / 补给」求助，响应后自动建立对话。
- **消息聊天**：支持发送文字和图片；长按会话可删除（仅对自己隐藏，对方不受影响，新消息到来后会重新出现）。
- **行智 Agent**：基于 DeepSeek 与户外知识库的智能问答，支持多轮对话与图片提问。
- **个人中心**：登录状态持久化；真实头像，点击头像可从相册更换；提供离线安全包、健康档案等入口。

## 项目亮点

- 搭建专属户外知识库，支持 PDF、EPUB、TXT、Markdown、HTML、DOCX 和图片上传，扫描版 PDF 与图片自动 OCR。
- 使用 Milvus 稠密向量 + BM25 混合检索（RRF 融合），为 Agent 提供更贴合户外场景的知识上下文。
- 首页融合定位、天气与海拔数据，自动给出低/中/高风险等级和应对建议。
- 互助对话支持图片消息与按用户删除，不依赖第三方 IM 服务。

## 技术栈

- **App**：Flutter、flutter_map、geolocator、image_picker
- **后端**：Spring Boot 3、MyBatis-Plus、MySQL、Milvus
- **管理后台**：Vue 3、Vite
- **AI 服务**：DeepSeek、SiliconFlow（bge-m3 向量、PaddleOCR-VL OCR）
- **第三方数据**：高德地图、BigDataCloud、Open-Meteo

## 目录结构

```text
XingZhi/
├── app-flutter/        Flutter Android 客户端
├── admin-frontend/     Vue 3 管理后台
├── backend/            Spring Boot 后端
├── db/                 MySQL 建表与初始化脚本
├── deploy/milvus/      Milvus Docker Compose
├── preview/            APK 与预览页
└── web/                README 效果图
```

## 快速开始

1. **初始化数据库**：创建 `outdoor_help` 数据库，依次导入 `db/` 下的 SQL 脚本。
2. **启动 Milvus**：
   ```bash
   docker compose -f deploy/milvus/docker-compose.yml up -d
   ```
3. **配置后端**：复制 `backend/src/main/resources/application-example.yml` 为 `application.yml`，填写 MySQL、DeepSeek、SiliconFlow 等配置（`application.yml` 已被忽略，不会提交）。
4. **启动后端**：
   ```bash
   cd backend
   mvn spring-boot:run
   ```
   默认端口 `8080`。
5. **启动管理后台**：
   ```bash
   cd admin-frontend
   npm install
   npm run dev
   ```
   默认地址 `http://localhost:5174`，进入「知识库」即可上传资料。
6. **构建 App**：
   ```bash
   cd app-flutter
   flutter build apk --release --dart-define=API_BASE_URL=http://<电脑局域网IP>:8080
   ```
   后端地址在编译时固定，电脑 IP 变化后需要重新打包；不传该参数时 Android 默认 `http://10.0.2.2:8080`。

手机与电脑需连接同一 Wi-Fi，并放行后端 8080 端口。更多手机安装与使用说明见 [`app-flutter/README.md`](./app-flutter/README.md)，安装包位于 `preview/xingzhi-android.apk`。

## 效果图

> 以下为早期界面截图，最新界面请以实际 App 为准。

![首页](./web/首页.png)
![消息](./web/消息.png)
![求助登录前](./web/求助登录前.png)
![求助登录后](./web/求助登录后.png)
![智能](./web/智能.png)
![我的登录前](./web/我的登录前.png)
![我的登录后](./web/我的登录后.png)
![紧急联系人](./web/紧急联系人.png)
![离线安全包](./web/离线安全包.png)
