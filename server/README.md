# server · 服务端运行文件

<div align="center">

**服务端可执行文件不在本仓库，从 Releases 下载**

[![下载服务端](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-%E6%9C%8D%E5%8A%A1%E7%AB%AF%20Linux%20x86__64-brightgreen?style=for-the-badge)](https://github.com/flowesy/woaikan_free/releases/latest)

</div>

---

这个目录放的是**服务端运行所需的配置文件与数据**，不含程序本体。

## 目录内容

| 文件 | 说明 | 是否提交 |
|---|---|---|
| `.env` | 从 `.env.example` 复制后填写。含数据库口令与 COS 密钥 | **不提交**（已在 `.gitignore` 排除） |
| `.env.example` | 配置模板，45 项，逐项带注释 | 提交 |
| `sql/init.sql` | 建库脚本：44 张表 + 初始数据 | 提交 |
| `sql/README.md` | 导入步骤与管理员账号 | 提交 |
| `data/` | 运行时数据（日志、缓存） | **不提交** |

## 部署顺序

1. **申请授权** —— 服务端按域名授权，未授权无法正常提供接口。开源版授权免费，进 QQ 群 **814118166** 提供你的接口域名即可
2. 从 [Releases](https://github.com/flowesy/woaikan_free/releases/latest) 下载服务端可执行文件，放到服务器上（可以放这个目录，也可以放 `/opt/app/`）
3. 建库并导入 `sql/init.sql`
4. `cp .env.example .env`，填写数据库、COS、邮件、QQ 四项配置
5. 启动可执行文件

完整步骤见 [../docs/03-服务端.md](../docs/03-服务端.md)。

```bash
chmod +x aikan-api
./aikan-api
```

## 两个必须知道的点

**1. `.env` 与可执行文件放同一目录，或在该目录启动。**

配置查找方式是从当前工作目录向上最多找 4 层 `.env`。用 systemd 托管时，在 service 里写 `WorkingDirectory`。

**2. 轮换 `COS_SECRET_KEY` 会让所有管理员掉登录。**

这个密钥不只是对象存储用，还参与派生后台会话签名密钥。

---

<div align="center">

此版本为我爱看开源版，pro版请联系QQ群聊：814118166

</div>
