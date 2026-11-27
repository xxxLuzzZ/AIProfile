# Orca 配置说明

## 纳入统一档案的部分
- `rules/` → 挂载到 Orca `antigravity-chat/config/rules`
- `skills/` → 挂载到 Orca `antigravity-chat/config/skills`

## 严禁纳入档案的部分（设备绑定/运行态/敏感）
- `profiles/*/account-session.json.enc`
- `orca-e2ee-keypair.json`
- `agent-session-authority.key`
- `orca-devices.json`
- `*.db`、`*.lock`、`Cache/`、`logs/`

换机后在 Orca 中重新登录账号即可自动重建会话与密钥。