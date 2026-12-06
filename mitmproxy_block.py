# 网络层斩源（可选，仅针对服务端下发的广告）
# 用法: mitmproxy -s mitmproxy_block.py
# 手机 WiFi 代理指向电脑 8080，装并信任 mitmproxy 证书
#
# 原则：按"路径"匹配广告接口，不按域名一刀切——酷狗的 API 域名和
# 业务接口混用，屏蔽整个域名会误伤播放/登录/推荐。
# 先开 mitmproxy 抓一次启动流量，把实际的广告接口路径加进 AD_PATH_KEYWORDS。

AD_PATH_KEYWORDS = [
    "/ad/", "/ads/", "/advert", "/splash", "/banner",
    "/gdt", "/pangolin", "/tmead", "/rewardad", "/operate/ad",
]

# 命中后直接让连接失败（0.0.0.0），比改响应体安全：
# 不改响应 → 不触发服务端的签名/完整性校验。
def request(flow):
    url = flow.request.pretty_url
    path = flow.request.path
    if any(k in path.lower() or k in url.lower() for k in AD_PATH_KEYWORDS):
        flow.request.host = "0.0.0.0"
        flow.request.port = 80
