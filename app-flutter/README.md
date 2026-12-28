# 行智 Android 客户端（Flutter）

## 已实现功能

- **附近地图**：真实地图（高德瓦片，无需 API Key）、当前定位与 3 公里范围圈、附近待响应求助标记
- **定位**：Android 原生 `LocationManager` 同时监听 GPS 与 NETWORK provider（不依赖 Google Play 服务，避开国产 ROM 室内只等 GPS 的问题），同时与 `geolocator` 多精度定位竞速，并保留最近定位缓存兜底；地图显示时自动纠偏为高德 GCJ-02 坐标；仍失败才使用默认位置（四姑娘山镇），首页会显示失败原因并可点「重新定位」
- **发布求助**：带当前坐标发布，支持 急救 / 路线 / 补给 分类
- **响应与互助对话**：响应求助后自动建立对话并进入聊天页；「消息」页展示会话列表、未读数和聊天记录，聊天页每 2.5 秒轮询新消息；支持**发送图片**（相册选择、可带文字说明、点击图片放大）；**长按会话可删除**（仅对自己隐藏，对方不受影响，新消息会重新出现）
- **真实头像**：会话列表、聊天页、个人页显示用户上传的头像（未设置时显示默认图标）；「我的」页面点击头像可从相册选择并上传修改
- **首页真实位置信息**：显示当前定位的中文详细地址（省市区 + 最近道路 + 门牌号 + 周边地标描述）、经纬度、实时天气（温度/体感/天气现象）和基于天气+海拔生成的风险等级与建议（后端 `/app/location/info` 优先调用高德反向地理编码，失败时回退 BigDataCloud，天气来自 Open-Meteo）
- **行智 Agent**：AI 对话（DeepSeek + 知识库 RAG，支持图片）
- **首页 SOS**：暂时改为点击后直接调起系统拨号盘拨打 `199292101191`
- **登录持久化**：登录后重启 App 无需重新登录
- **底部导航适配**：已处理系统手势条/导航栏安全区，不再被系统导航栏遮挡

## 构建 APK

```bash
cd app-flutter
flutter pub get
flutter build apk --release --dart-define=API_BASE_URL=http://<电脑局域网IP>:8080
```

产物路径：

```text
app-flutter/build/app/outputs/flutter-apk/app-release.apk
```

> 后端地址在编译时固定，App 内不显示也不允许用户修改；电脑局域网 IP 变化后需要重新打包。
> 不传 `--dart-define=API_BASE_URL` 时：Android 默认 `http://10.0.2.2:8080`（模拟器访问宿主机），Web/桌面默认 `http://localhost:8080`。

## 手机使用步骤

1. 电脑启动 MySQL、Milvus 和后端（8080 端口，Spring Boot 默认监听 `0.0.0.0`）。
2. 首次使用执行 `db/help_conversation.sql` 建互助对话表（`help_conversation`、`help_message`）。
3. 手机与电脑连接**同一个 Wi-Fi**；Windows 防火墙必须放行 TCP 8080 入站（或放行后端使用的 `java.exe`）。本机已添加规则 `XingZhi Backend 8080`（允许 TCP 8080 入站）；换网络/换电脑时注意重新放行。
4. 安装并打开 APK，进入「我的」注册/登录账号；首次使用地图时允许定位权限。
5. 测试互助流程：用账号 A 在「求助」页发布需求；用账号 B 登录后在「求助」页地图或列表里点「响应」，即可进入对话；双方在「消息」页继续聊天。

## Android 权限说明

- `INTERNET`：访问后端与地图瓦片
- `ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`：获取当前位置
- 已开启 `usesCleartextTraffic`，允许局域网 HTTP 访问后端
- SOS 使用 `tel:` 调起系统拨号盘，不需要 `CALL_PHONE` 权限
