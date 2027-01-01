# Phone Agent

**用 Android 手机把任务发给自己的 Agent，断线后回来取结果。** 手机负责提交、续接和取回文件，模型、工具和执行流程沿用你机器上的原生 CLI。

[English](README.md) · [安装](docs/SETUP.md) · [网关](docs/GATEWAY.md) · [验收](docs/VALIDATION.md) · [安全边界](SECURITY.md) · [MIT](LICENSE)

## 先跑一次断线恢复

在 Linux 或 macOS 上使用 Python 3.11+。演示用临时目录、真实本地 HTTP 和 WebSocket 连接以及模拟执行器，无需手机、模型账号或 API Key。

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r server/requirements.lock
.venv/bin/python -IB tools/demo_continuity.py
```

客户端收到持久化回执就断开。执行器完成任务后，服务在另一个端口重启。客户端恢复会话，用原消息 ID 再发一次，下载并校验产物，最后撤销配对。演示会检查执行器是否只运行了一次。

> PASS | paired once | resumed after restart | one execution | artifact verified | revoked

## Core 0.2 升级了什么

| 使用场景 | 实际行为 |
| --- | --- |
| 主入口不可用 | 可切到预先配置的备用 HTTPS 入口。认证被拒时不会换线路重试。 |
| 想知道当前走哪条线、允许做什么 | 在「设置 → 设备与连接」查看已建立会话的线路，单独刷新设备权限。 |
| 只允许某台手机收发文字 | 配对时加 `--text-only`。服务端拒绝附件提交、上传和下载。 |
| 停用某台手机 | 在服务主机执行 `server/manage.py --revoke DEVICE_ID`，两条线路共用撤销结果。 |

## 两条远程线路，共用一个服务

```mermaid
flowchart TD
    Phone["Android · Flutter"] --> Direct["USB 本地开发"]
    Phone --> Primary["HTTPS 主入口"]
    Phone -.-> Backup["HTTPS 备用入口"]
    Direct --> Core["Phone Agent Core"]
    Primary --> Core
    Backup --> Core
    Core <--> State[("SQLite + 产物")]
    Core --> Adapter["JSON 适配器"]
    Adapter --> CLI["原生 Agent CLI"]
```

本地开发可选 USB，远程使用需配置可信 TLS 网关。两条远程线路共用同一套任务、会话、设备授权和文件。备用入口能应对单条线路故障，执行主机仍须在线。

**收到回执意味着任务已入库。** 完成结果另行返回。重连后按顺序回放历史，重复发送相同请求会复用原回执，同一消息 ID 携带不同内容会被拒绝。执行过程中服务意外退出时，系统会标记任务中断，留给操作者核对外部影响后再决定是否重做。

## 接入自己的 CLI

1. 按[安装文档](docs/SETUP.md)配置服务端、构建 Android 应用。默认只连接本机。
2. 在服务主机批准配对。远程使用可参考[网关示例](docs/GATEWAY.md)。
3. 接入受信任的 JSON 适配器，或使用[标准输入输出适配器](server/native_runner.py)。单独限制执行器的系统权限，纯文本模式仍可触发执行器调用工具。

**从 0.1 升级前**，备份状态目录并同步更新两端。旧版 TLS 客户端需要重新配对一次，新配对有独立历史。详见[升级说明](docs/SETUP.md#upgrade-from-01)。

开源版提供通用单角色客户端与服务端源码。使用者自行配置执行器、凭据与签名。发布包不含托管服务、私人角色配置、设备控制隧道或预编译 APK。

[更新记录](docs/RELEASE_NOTES_v0.2.0.md) · [参与贡献](CONTRIBUTING.md) · 相关项目 [DeepMemo](https://github.com/uestcyang/deepmemo) 和 [Coldstore](https://github.com/uestcyang/coldstore)
