import SwiftUI
import JuggleCore
import JuggleText

/// 需要输入或确认的操作都交给任务面板，双击小窗里的任务也是去那里看它。小窗关闭后，面板仍持有这次请求。
struct DetailRequest: Equatable {
    enum Action: Equatable { case open, rename, add, delete, ignore, when(When) }
    let id: UUID
    let action: Action
}

extension AppModel {
    func request(_ item: Item, _ action: DetailRequest.Action) {
        guard let current = engine.task(item.id) else { return }
        let here = section == .wait && TaskState(model: self, item: current).waiting != nil || section == .plan && engine.planDay(current, now) != nil
        if !here {
            section = engine.item(item.id) != nil ? .now : engine.isAhead(current, now) ? .plan : .later
        }
        if section == .plan { schedule.kind = .list } // 日历旁边没有详情
        detailRequest = DetailRequest(id: item.id, action: action)
        showTasks()
    }
}

struct FocusAction {
    let model: AppModel
    let item: Item
    var sub: Sub?
    var ball: Ball { model.ball(item, sub) }
    var stops: Bool { ball == .held && model.state.mainSubID == sub?.id }
    var title: String { stops ? L("结束专注") : ball == .held ? L("改成专注整个任务") : L("专注") }
    func perform() {
        model.act { stops ? $0.stop() : $0.play(item.id, sub: sub?.id) }
    }
}

struct TaskMenu: View {
    @ObservedObject var model: AppModel
    let item: Item
    var rename: (() -> Void)?
    /// 在哪里弹出月历；没有就去任务面板里弹
    var when: ((When) -> Void)?
    var stay: () -> Void = {}

    private var e: Engine { model.engine }

    var body: some View {
        if let current = e.task(item.id) {
            let focus = FocusAction(model: model, item: current)
            let state = TaskState(model: model, item: current)
            let active = e.item(item.id) != nil
            Button(focus.title, action: focus.perform)
            Button(L("完成")) { model.toggle(current, done: false) }
            if active || state.waiting != nil {
                Button(L("看过了")) { withAnimation(.snappy) { model.act { $0.glance(item.id) } } }
                    .disabled(!state.needsLook)
            }
            Divider()
            openChats(e.talks(of: item.id))
            Menu(L("归到别的任务下")) { TuckChoices(model: model, item: current) }
            moveChats(current)
            Divider()
            Menu(L("日期")) { choices(.date, current) }
            Menu(L("截止日期")) { choices(.deadline, current) }
            Menu(L("提醒")) { choices(.remind, current) }
            Menu(L("重复")) { RepeatChoices(model: model, item: current, stay: stay).pickerStyle(.inline) }
            Divider()
            Button(L("改名")) {
                if let rename { rename() } else { model.request(current, .rename) }
            }
            Button(L("添加子任务")) { model.request(current, .add) }
            if active {
                Button(L("放到稍后做")) { model.act { $0.putOff(item.id) } }
            } else if e.isAhead(current, model.now) {
                Button(L("改到今天")) { model.act { $0.setDue(item.id, Engine.day(Date())) } }
            } else {
                Button(L("加入进行中")) { model.act { $0.bringIn(item.id) } }
            }
            if current.dirs.isEmpty { Divider() } // 有目录时，那一组自己带分隔线
            directories(current)
            Button(L("删除…"), role: .destructive) { model.request(current, .delete) }
        } else if let done = model.state.done.last(where: { $0.id == item.id }) {
            Button(L("放回进行中")) { model.toggle(done.item, done: true) }
            openChats(model.state.talks.filter { done.sessions.contains($0.id) })
        }
    }

    private func choices(_ kind: When, _ current: Item) -> some View {
        WhenChoices(model: model, item: current, kind: kind, stay: stay) {
            if let when { when(kind) } else { model.request(current, .when(kind)) }
        }
    }

    @ViewBuilder private func openChats(_ talks: [Talk]) -> some View {
        let local = talks.filter { !$0.isShadow }.sorted { $0.lastAt > $1.lastAt }
        if local.count == 1, let talk = local.first {
            Button(L("打开对话")) { model.reveal(talk) }
        } else if !local.isEmpty {
            Menu(L("打开对话")) {
                ForEach(local) { talk in Button(talk.displayName) { model.reveal(talk) } }
            }
        }
    }

    @ViewBuilder private func moveChats(_ current: Item) -> some View {
        let list = e.listedTalks(of: current).filter { e.canMove($0, from: current) }
        if list.count == 1, let talk = list.first {
            Menu(L("把对话“{1}”归到", talk.displayName)) { TalkChoices(model: model, item: current, talk: talk) }
        } else if !list.isEmpty {
            Menu(L("把对话归到")) {
                ForEach(list) { talk in
                    Menu(talk.displayName) { TalkChoices(model: model, item: current, talk: talk) }
                }
            }
        }
    }

    @ViewBuilder private func directories(_ current: Item) -> some View {
        if !current.dirs.isEmpty {
            Section(L("归到这个任务的目录：{1}", current.dirNames)) {
                Button(L("不再归到这里")) { model.act { $0.releaseDirs(item.id) } }
            }
        }
        ForEach(e.availableDirs(item.id), id: \.self) { dir in
            Button(L("以后 {1} 里新开的对话都算它", (dir as NSString).lastPathComponent)) {
                if e.availableDirs(item.id).contains(dir) { model.act { $0.claim(dir: dir, to: item.id) } }
            }
        }
        if e.ignorableDir(item.id) != nil {
            Button(L("忽略这个目录…"), role: .destructive) { model.request(current, .ignore) }
        }
    }
}

struct TuckChoices: View {
    @ObservedObject var model: AppModel
    let item: Item

    var body: some View {
        let others = model.state.items.filter { $0.id != item.id }
        if others.isEmpty {
            Text(L("还没有别的任务可以归"))
        } else {
            choices(others, withDirs: false)
            if !item.dirs.isEmpty || !model.engine.availableDirs(item.id).isEmpty {
                Divider()
                Menu(L("以后这个目录里新开的对话也一起")) { choices(others, withDirs: true) }
            }
        }
    }

    private func choices(_ others: [Item], withDirs: Bool) -> some View {
        ForEach(others) { target in
            Button(target.name) {
                model.tuck(item.id, under: target.id, withDirs: withDirs)
            }
        }
    }
}
