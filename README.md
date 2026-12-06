# KGNoAd Clean

酷狗音乐概念版 `com.kugou.kgyouth` 5.3.3 运行时去广告 tweak（干净重写版）。

只做广告本身（开屏 / 弹窗 / Banner），不做任何功能精简。源码仅适用于 5.3.3。

## 与旧版的区别

旧版 v4→v10c 在去广告之外混入了直播/K歌/游戏/商城/赚钱入口/首页卡片隐藏/首页固定/视图树扫描等"精简功能"，代码层层叠加且是多次白屏闪退后打的补丁。

本版只保留经过验证的技术底座，结构简化为：

- **数据层 DataHooks**（启动即挂）：广告数据源请求返回空，断供给
- **展示层 ShowHooks**（8 秒后挂）：拦最终 show 出口，兜底覆盖服务端下发
- 运行时挂载（`objc_getClass` + `method_setImplementation`），多时机重试，适配 LiveContainer
- 不删代码、不隐藏 view、不遍历全类 → 不会因服务端配置刷新而"复活"，也不碰看门狗红线

## 编译

GitHub Actions 在 push 到 `main`/`master` 或手动 `workflow_dispatch` 时编译，产物为 artifact `KGNoAd-Clean` 里的 `kugou_noad_clean.dylib`。

本地编译（macOS + Theos）：

```bash
export THEOS=~/theos
make clean && make -j2 DEBUG=0
# 产物: .theos/obj/kugou_noad_clean.dylib
```

## 安装（LiveContainer）

1. LiveContainer → 模块 → 新建文件夹「酷狗概念版」→ 导入 `kugou_noad_clean.dylib`
2. App 列表 → 长按酷狗概念版 → 设置 → 模块文件夹 → 选「酷狗概念版」
3. 重启 App 生效

LiveContainer 会自动对 dylib 签名，无需重签 IPA。

## 网络层斩源（可选）

若服务端下发的广告仍漏网（展示层兜底应该已拦住，Network 层用于减少无效请求）：

```bash
pip install mitmproxy
mitmproxy -s mitmproxy_block.py
```

手机 WiFi 代理指向电脑 8080，安装并信任 mitmproxy 证书。

**先抓一次启动流量**，把实际广告接口路径补进 `AD_PATH_KEYWORDS`。按路径匹配、不按域名，避免误伤业务接口；命中后断连（改 host 为 0.0.0.0），不修改响应体，避免触发服务端校验。

## 验证清单

- 开屏：冷启动 + 热启动各一次
- 弹窗：首页 / 播放页 / 我的页各停留 30 秒
- Banner：搜索页、评论页、我的页
- 核心功能：播放、登录、搜索、下载、会员购买
- 连续用 3-5 天确认广告不复活（运行时 hook 的核心验证点）

## 回滚

出问题先在 LiveContainer 里关掉该模块文件夹即可，无需重装 App。
