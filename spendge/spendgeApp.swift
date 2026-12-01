//
//  spendgeApp.swift
//  spendge
//
//  Created by leon on 2026/8/5.
//

import SwiftUI
import SwiftData

@main
struct spendgeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var container: ModelContainer
    @State private var importRefreshWork: DispatchWorkItem?
    @Environment(\.scenePhase) private var scenePhase

    init() {
        LaunchTrace.mark("app.init")
        _container = State(initialValue: ModelContainerProvider.make())
        LaunchTrace.mark("container.ready")
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.canvas
                    .ignoresSafeArea()

                // 顶部渐变的颜色与位置都来自主题 token
                LinearGradient(
                    stops: Palette.current.gradientStops.map {
                        Gradient.Stop(color: $0.color, location: $0.location)
                    },
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                RootView()
                    // 全站正文用近黑（#1F2937），不用系统纯黑
                    .foregroundStyle(Color.textPrimary)
                    .task {
                        rollOverMonthIfNeeded()

                        // 同步事件在 App 存活期间就要收，设置页不可见也要更新「上次同步」
                        CloudSyncMonitor.shared.start()
                    }
                    .onChange(of: scenePhase) { _, phase in
                        // App 常驻后台跨过月末时 .task 不会重跑，回前台补一次
                        guard phase == .active else { return }
                        rollOverMonthIfNeeded()
                    }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cloudDataImported)) { _ in
                // 导入事件会连续来几条，合并成一次刷新
                importRefreshWork?.cancel()
                let work = DispatchWorkItem {
                    let context = container.mainContext
                    _ = try? context.fetch(FetchDescriptor<Transaction>())
                    _ = try? context.fetch(FetchDescriptor<Goal>())
                    _ = try? context.fetch(FetchDescriptor<GoalAchievement>())
                    _ = try? context.fetch(FetchDescriptor<DayConfirmation>())
                    _ = try? context.fetch(FetchDescriptor<TrophyUnlock>())
                    DefaultData.dedupeRecords(context: context)
                    LaunchTrace.mark("cloud.import.refreshed")
                }
                importRefreshWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
            }
            .onReceive(NotificationCenter.default.publisher(for: .cloudSyncResyncRequested)) { _ in
                resyncCloudKit()
            }
            .onReceive(NotificationCenter.default.publisher(for: .cloudSyncPreferenceChanged)) { _ in
                // 同一份 store 换成另一种 CloudKit 配置；异步重建，避免在视图更新中换容器
                DispatchQueue.main.async {
                    container = ModelContainerProvider.make()
                    LaunchTrace.mark("container.rebuilt")
                }
            }
        }
        .modelContainer(container)
    }

    /// 跨月补发循环目标，并把已经走完的周期固化成达成记录（两者都幂等）
    @MainActor
    private func rollOverMonthIfNeeded() {
        let context = container.mainContext
        try? GoalService(context: context).carryForwardIfNeeded()
        try? GoalService(context: context).materializeAchievements()
    }

    /// 重新同步：先用 .none 重建容器（本地数据不动、断开 CloudKit），
    /// 隔几秒再按用户开关重建一次，让同步从头做一遍全量导入。
    private func resyncCloudKit() {
        // 只覆盖这一次的容器配置，不动用户开关；中途被杀也不会把同步留在关闭状态
        container = ModelContainerProvider.make(cloudKitEnabled: false)
        LaunchTrace.mark("container.rebuilt.offline")

        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            container = ModelContainerProvider.make()
            LaunchTrace.mark("container.rebuilt.resync")
            CloudSyncMonitor.shared.finishResync()
        }
    }
}
