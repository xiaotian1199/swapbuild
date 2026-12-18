# 小天治疗助手 · iOS 版（0.1 骨架）

## 当前状态（v0.1）
- 3 个页面：治疗 / 练兵 / 设置（SwiftUI）
- 启动 VPN：`NEPacketTunnelProvider` + Tun2SocksKit（hev-socks5-tunnel）把流量送进
  扩展内的 SOCKS5 服务（纯透传，暂未接入自动治疗/自动训练协议逻辑）
- 构建：GitHub Actions（macOS 运行器）产出**未签名 IPA**，用全能签重签

## 把工程传到 GitHub
1. GitHub 新建仓库（Private 可以）
2. 把本文件夹里的所有内容（App、Shared、Tunnel、project.yml、.github）上传到仓库根目录
   （Add file → Upload files，可以直接拖文件夹，注意保留 `.github/workflows/build.yml`）
3. 进入仓库 Actions 页 → 选「Build unsigned IPA」→ Run workflow
4. 等构建完成，下载 artifact「HealTool-unsigned-ipa」，解压得到 `HealTool-unsigned.ipa`

## 全能签
- 需要签名证书的 Provisioning Profile 同时覆盖两个 Bundle ID：
  - 主 App：`com.xiaotian.heal.tool`
  - VPN 扩展：`com.xiaotian.heal.tool.tunnel`
- 两个 App ID 都要开 Network Extensions（Packet Tunnel）能力，否则扩展装不上
- 签完安装后：打开 App → 点「启动并进入游戏」→ 允许 VPN 配置

## 下一版
- 协议层：sproto 编解码 + schema 解密 + 30101 端口游戏连接拦截
- 自动治疗（req_hospital_heal_soldier 等）、自动训练（兵种轮换 / 数量 / 间隔 / 加速道具 / 没道具才用钻石）
