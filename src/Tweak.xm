/* KGNoAd Clean — 酷狗音乐概念版 (com.kugou.kgyouth 5.3.3) 运行时去广告
 *
 * 设计思路（与旧版 v4~v10c 的区别）：
 *  - 只做广告本身：开屏 / 弹窗 / Banner。不碰直播/K歌/游戏/商城/赚钱入口/
 *    首页卡片/首页固定/视图树扫描——那些是"精简功能"，不是去广告，且是崩溃源。
 *  - 运行时挂载：objc_getClass + method_setImplementation，多时机重试。
 *    LiveContainer 里 tweak 加载早于客制 App 类注册，Logos %hook 在 %ctor
 *    拿不到类会全部失效，所以不用 %hook。
 *  - 两层封堵（对应"本地弹 + 服务端下发"混合场景）：
 *      数据层 DataHooks：启动即挂，广告数据源请求返回空 —— 断供给
 *      展示层 ShowHooks：8 秒后挂，拦最终 show 出口 —— 兜底，服务端怎么下发都不显示
 *  - 不动原包、不删代码，服务端配置刷新无法把广告"补回来"（静态精简才会复活）。
 *  - 不进启动同步路径做重活（无 objc_copyClassList 全类遍历、无视图树扫描），
 *    避开 ~8.4 秒看门狗红线。
 *
 * 类名来自对 5.3.3 的逆向，仅适用于该版本；换版本需重新定位。
 */

@import Foundation;
@import UIKit;
#import <objc/runtime.h>

#define KGLog(...) NSLog(@"[KGNoAd] " __VA_ARGS__)

#pragma mark - 通用空实现

static void KGNoop(id self, SEL _cmd, ...) {}
static id    KGNoopNil(id self, SEL _cmd, ...) { return nil; }
static BOOL  KGNoopFalse(id self, SEL _cmd, ...) { return NO; }

typedef void (^KGBlock)(id);
static void KGCallBlock(id block) { if (block) { ((KGBlock)block)(nil); } }

/* block 参数位置精确对应——旧版踩过坑：把普通对象当 block 调用会闪退 */
static void KGNoopCB1(id self, SEL _cmd, id block) { KGCallBlock(block); }
static void KGNoopCB1Second(id self, SEL _cmd, id a, id block) { KGCallBlock(block); }
static void KGNoopCB2(id self, SEL _cmd, id ok, id err) { KGCallBlock(ok); }
static void KGNoopCB3(id self, SEL _cmd, id a, id ok, id err) { KGCallBlock(ok); }
static void KGNoopCB3Bool(id self, SEL _cmd, BOOL a, id ok, id err) { KGCallBlock(ok); }
static void KGNoopCB4Bool(id self, SEL _cmd, BOOL a, id b, id ok, id err) { KGCallBlock(ok); }
static void KGNoopCB4Id(id self, SEL _cmd, id a, id b, id ok, id err) { KGCallBlock(ok); }
static void KGNoopQueue4(id self, SEL _cmd, id alert, unsigned long long sort,
                         double delay, id completeBlock) { KGCallBlock(completeBlock); }
static void KGNoopQueue5(id self, SEL _cmd, id alert, unsigned long long sort,
                         double delay, id willBegin, id complete) {
    KGCallBlock(willBegin);
    KGCallBlock(complete);
}
static void KGNoopWatchVip(id self, SEL _cmd, id view, unsigned long long source, id completion) {
    KGCallBlock(completion);
}

#pragma mark - Hook 表

typedef struct {
    const char *cls;        // 类名（objc_getClass）
    const char *sel;        // 方法名
    IMP         imp;        // 替换实现
    BOOL        installed;  // 已挂载标记
} KGHook;

/* ============ 数据层：启动即挂 ============
 * 广告数据源请求直接返回空，从源头断供（本地缓存 + 服务端请求一起断）。
 * 带 block 的方法必须回调，否则业务流程卡在"等待广告"。
 */
static KGHook kDataHooks[] = {
    /* 开屏数据源 */
    {"KGSplashHttpDao", "requestSplashListWithDownloadAds:Error:", (IMP)KGNoop, NO},
    {"KGSplashHttpDao", "requestRealTimeSplashWithDownloadAds:isStartSplash:error:", (IMP)KGNoop, NO},
    {"KGSplashHttpDao", "requestDownloadSplashResourceWithError:andError:", (IMP)KGNoop, NO},
    {"KGSplashHttpDao", "requestDownloadSplashAudioWithModel:andError:", (IMP)KGNoop, NO},
    {"SplashDBDao", "getNotExpiredSplashs", (IMP)KGNoopNil, NO},
    {"SplashDBDao", "getAvailableSplashs", (IMP)KGNoopNil, NO},

    /* Banner / 信息流广告数据源 */
    {"ADBannerBLL", "requestBlueTipAdInfo:successBlock:errorBlock:", (IMP)KGNoopCB3, NO},
    {"ADBannerBLL", "requestMineLinkAdInfos:successBlock:errorBlock:", (IMP)KGNoopCB3, NO},
    {"ADBannerBLL", "requestTodaySongBannerAdInfo:", (IMP)KGNoop, NO},
    {"ADBannerBLL", "requestSearchBannerAdInfoWithLoadAds:successBlock:errorBlock:", (IMP)KGNoopCB3Bool, NO},
    {"ADBannerBLL", "requestCommentBannerAdInfoWithLoadAds:songInfo:successBlock:errorBlock:", (IMP)KGNoopCB4Bool, NO},
    {"ADBannerBLL", "requestMyInfoPageAdInfoWithSuccessBlock:errorBlock:", (IMP)KGNoopCB2, NO},
    {"YouthHomeChannelBannerBLL", "requestBannerListWithSuccessBlock:failBlock:", (IMP)KGNoopCB2, NO},
    {"YouthHomeChannelBannerBLL", "requestBannerListWithBusiParam:biz:successBlock:failBlock:", (IMP)KGNoopCB4Id, NO},
    {"KGMusicHomeBannerBLL", "getBannerInfoWithResultBlock:errorBlock:", (IMP)KGNoopCB2, NO},

    /* 激励广告曝光/点击上报（拦了不影响功能，减少无效请求） */
    {"YouthAdvertBiManager", "sendEnterExposureBIWithSourceId:", (IMP)KGNoop, NO},
    {"YouthAdvertBiManager", "sendEnterExposureBIWithSourceId:extraDict:", (IMP)KGNoop, NO},
    {"YouthAdvertBiManager", "sendEnterClickBIWithSourceId:", (IMP)KGNoop, NO},
    {"YouthAdvertBiManager", "sendEnterClickBIWithSourceId:type:", (IMP)KGNoop, NO},
};
static const NSUInteger kDataHookCount = sizeof(kDataHooks) / sizeof(kDataHooks[0]);

/* ============ 展示层：延迟挂载 ============
 * 兜底拦截最终展示出口。服务端下发的广告数据即使绕过数据层，
 * 最终也要走这里 show，拦住就不显示。
 * 关键：show/调度类必须在启动完成后挂，%ctor 阶段置空会卡启动白屏。
 */
static KGHook kShowHooks[] = {
    /* --- 开屏展示 --- */
    {"KGSplashAndGuideViewManager", "showSplashOrGuideViewWithLaunchOption:", (IMP)KGNoop, NO},
    {"YouthSplashAdvertManager", "checkAndShowSplashWithIsHotLaunch:", (IMP)KGNoop, NO},
    {"YouthSplashAdGatherBLL", "showSplashAd:", (IMP)KGNoop, NO},
    {"TMEAdOperateSplash", "loadAdAndShowSplashWithCustomUIModel:", (IMP)KGNoop, NO},
    {"TMEAdOperateSplash", "loadAdAndShowSplashWithCustomUIModel:inContainerView:", (IMP)KGNoop, NO},
    {"TMEAdOperateSplash", "showSplashWithOrder:withCustomUI:", (IMP)KGNoop, NO},
    {"TMEAdOperateSplash", "showSplashWithOrder:withCustomUI:inContainerView:", (IMP)KGNoopFalse, NO},
    {"TMEAdOperateSplashManager", "showSplashWithOrder:withCustomUI:inContainerView:", (IMP)KGNoopFalse, NO},
    {"TMEAdOperateSplashManager", "p_showAdWithCustomUIModel:inContainerView:", (IMP)KGNoop, NO},

    /* --- 弹窗中台总线：统一截断，不逐张截图补入口 --- */
    {"KGAlertManager", "showAlert:", (IMP)KGNoop, NO},
    {"KGAlertManager", "showAlertArray:", (IMP)KGNoop, NO},
    {"KGAlertManager", "toShowNextJob", (IMP)KGNoop, NO},
    {"KGAlertManager", "checkToShowJob:", (IMP)KGNoop, NO},
    {"KGAlertManager", "checkToShowJob:control:", (IMP)KGNoop, NO},
    {"KGAlertManager", "checkAndHandleAlertJob:", (IMP)KGNoopFalse, NO},
    {"KGAlertManager", "checkAndHandleAlertJobStrictly:", (IMP)KGNoopFalse, NO},
    {"KGAlertLaunchManger", "checkToShowAlert", (IMP)KGNoop, NO},
    {"KGAlertLaunchManger", "showSplash:", (IMP)KGNoop, NO},
    {"KGAlertLaunchManger", "restoreShowAlert", (IMP)KGNoop, NO},
    {"KGAlertLaunchManger", "kgAlertManagerWillShowWithJob:", (IMP)KGNoopFalse, NO},
    {"KGAlertLaunchManger", "kgAlertManagerShowAlert:", (IMP)KGNoop, NO},
    {"KGAlertLaunchManger", "kgAlertManagerCanApearWithJob:", (IMP)KGNoopFalse, NO},
    {"KGAlertLaunchManger", "kgAlertManagerCanShowNextJob", (IMP)KGNoopFalse, NO},
    {"KGAlertLaunchManger", "kgAlertManagerCanPassRuleWithJob:", (IMP)KGNoopFalse, NO},
    {"YouthAlertQueueManager", "checkQueueAndShowWithAlert:sort:delay:showCompleteBlock:", (IMP)KGNoopQueue4, NO},
    {"YouthAlertQueueManager", "checkQueueAndShowWithAlert:sort:delay:willBeginShowBlock:showCompleteBlock:", (IMP)KGNoopQueue5, NO},
    {"YouthAlertQueueManager", "checkQueueAndShowWithWillShowJob:", (IMP)KGNoop, NO},
    {"YouthAlertQueueManager", "checkAndShowNextFromQueue", (IMP)KGNoop, NO},
    {"YouthAlertQueueManager", "showAlert:", (IMP)KGNoopNil, NO},
    {"YouthAlertQueueManager", "addToWillShowQueue:", (IMP)KGNoop, NO},
    {"KGAlertResCtrlManager", "launchAlertPopupCheck:completeBlock:", (IMP)KGNoopCB1Second, NO},
    {"KGAlertResCtrlManager", "asyncCheckAlertJobCanShow:completeBlock:", (IMP)KGNoopCB1Second, NO},
    {"KGAlertResCtrlManager", "canShowInCurrentPage:reason:", (IMP)KGNoopFalse, NO},
    {"KGAlertResCtrlManager", "canShowInHomeFindTab:", (IMP)KGNoopFalse, NO},
    {"KGAlertResCtrlManager", "canShowInH5Page:", (IMP)KGNoopFalse, NO},
    {"KGAlertResCtrlManager", "canShowInCurrentTab:", (IMP)KGNoopFalse, NO},
    {"YouthOperateAlertManager", "checkShow", (IMP)KGNoop, NO},
    {"YouthOperateAlertManager", "showAlertView", (IMP)KGNoop, NO},
    {"YouthOperateAlertManager", "showOperateAlertViewWithImage:", (IMP)KGNoop, NO},

    /* --- 业务弹窗：签到 / VIP 到期 / 看广告畅听 --- */
    {"KGYouthHomeSecondFloorVipVc", "p_showCalendarSignInAlert:", (IMP)KGNoop, NO},
    {"YouthSecondFloorSigninListPopupView", "showWithTitle:subTitle:items:inContainerView:", (IMP)KGNoop, NO},
    {"YouthListenWelfareAlertView", "show", (IMP)KGNoop, NO},
    {"YouthVIPExpireManager", "checkShowVIPExpireAlertTest", (IMP)KGNoop, NO},
    {"YouthVIPExpireManager", "startCheck:", (IMP)KGNoop, NO},
    {"YouthVIPExpireManager", "isCanShow", (IMP)KGNoopFalse, NO},
    {"YouthVIPExpireManager", "isCanWvipAlertShow", (IMP)KGNoopFalse, NO},
    {"YouthVIPExpireManager", "checkShowExpireAd:", (IMP)KGNoopCB1, NO},
    {"YouthVIPExpireManager", "checkShowAd:", (IMP)KGNoopCB1, NO},
    {"YouthWatchToVipManager", "showWatchVideoToVipTip:", (IMP)KGNoop, NO},
    {"YouthWatchToVipManager", "showGradientWatchVideoToVip:source:completion:", (IMP)KGNoopWatchVip, NO},
    {"YouthFreeListenPlayManager", "checkWillEndFreeAlertView", (IMP)KGNoop, NO},
    {"YouthFreeListenPlayManager", "canShowWebAlert:", (IMP)KGNoopFalse, NO},
    {"YouthFreeListenPlayManager", "p_canShowAlertViewInCurrentScene", (IMP)KGNoopFalse, NO},

    /* --- 播放页 / 封面 / 激励广告（v11B 新增：实测播放页插屏漏网） --- */
    {"YouthFreeModeCoverAdvertController", "showAlert", (IMP)KGNoop, NO},
    {"YouthWatchVideoFreeListenTipAlertView", "showShare", (IMP)KGNoop, NO},
    {"YouthFreeListenPlayManager", "popupGdtAdH5Url:", (IMP)KGNoopNil, NO},
    {"YouthAdvertRewardManager", "pSelectAutoShowWatchVideo:", (IMP)KGNoop, NO},
    {"YouthAdvertRewardManager", "checkAndShowAdditionalReward", (IMP)KGNoop, NO},
    {"TMEAdVipEarningModeManager", "getVipEarningModePopupConfig", (IMP)KGNoopNil, NO},
};
static const NSUInteger kShowHookCount = sizeof(kShowHooks) / sizeof(kShowHooks[0]);

#pragma mark - 挂载逻辑

static NSUInteger KGInstall(KGHook *list, NSUInteger count) {
    NSUInteger added = 0;
    for (NSUInteger i = 0; i < count; i++) {
        KGHook *h = &list[i];
        if (h->installed) { continue; }
        Class cls = objc_getClass(h->cls);
        if (!cls) { continue; }                 // 类还没注册，下一轮再试
        SEL sel = sel_registerName(h->sel);
        Method m = class_getInstanceMethod(cls, sel);
        if (!m) { continue; }
        method_setImplementation(m, h->imp);
        h->installed = YES;
        added++;
        KGLog(@"hooked %s -> %s", h->cls, h->sel);
    }
    return added;
}

#pragma mark - 时机调度

%ctor {
    KGLog(@"loaded for com.kugou.kgyouth 5.3.3 (clean build)");

    /* 1. 数据层：立即挂（只挂已知的、安全的请求入口） */
    KGInstall(kDataHooks, kDataHookCount);

    /* 2. 数据层分级重试：客制 App 类可能晚于 tweak 注册 */
    NSArray *fastDelays = @[@0.1, @0.5, @2.0, @5.0];
    for (NSNumber *d in fastDelays) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            KGInstall(kDataHooks, kDataHookCount);
        });
    }

    /* 3. 展示层：启动完成后再挂，绝不在 %ctor / 同步路径。
     *    DidBecomeActive 在首帧渲染后，安全；8 秒兜底防漏。 */
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        KGInstall(kShowHooks, kShowHookCount);
    }];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        KGInstall(kShowHooks, kShowHookCount);

        /* 展示层类懒加载重试：2 秒 × 60 次（覆盖首次进各页面才注册的类） */
        static NSTimer *showTimer = nil;
        static NSInteger ticks = 0;
        showTimer = [NSTimer scheduledTimerWithTimeInterval:2.0
                                                    repeats:YES
                                                      block:^(NSTimer *timer) {
            KGInstall(kShowHooks, kShowHookCount);
            if (++ticks >= 60) { [timer invalidate]; showTimer = nil; }
        }];
        if (showTimer) {
            [[NSRunLoop mainRunLoop] addTimer:showTimer forMode:NSRunLoopCommonModes];
        }
    });
}
