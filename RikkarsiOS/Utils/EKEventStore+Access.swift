// 统一申请日历事件访问权限。iOS 17 起可单独申请写入权限，旧版系统使用通用授权。

import EventKit

extension EKEventStore {
    func requestCalendarAccess(writeOnly: Bool = false) async throws -> Bool {
        if #available(iOS 17.0, *) {
            if writeOnly { return try await requestWriteOnlyAccessToEvents() }
            return try await requestFullAccessToEvents()
        }
        return try await requestAccess(to: .event)
    }
}
