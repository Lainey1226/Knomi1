import Foundation

enum Topic: String, CaseIterable, Identifiable {
  case today, plan, health, food, motion, luma, assistant, progress, visits, summary, history, chat,
    setup
  var id: Self { self }
  var module: Support? {
    switch self {
    case .health: .health
    case .food: .food
    case .motion: .motion
    case .luma: .luma
    case .assistant: .assistant
    default: nil
    }
  }
  var symbol: String {
    switch self {
    case .today: "sun.max"
    case .plan: "calendar.circle"
    case .progress: "chart.xyaxis.line"
    case .visits, .summary: "stethoscope"
    case .history: "clock.arrow.circlepath"
    default: module?.icon ?? "waveform"
    }
  }
  static func route(_ module: Support) -> Topic {
    allCases.first { $0.module == module } ?? .today
  }
}

struct Dialogue {
  var topic: Topic = .today
  var response = ""
  var page = 0
  var measured = Date()
  var home = true
  var includeGoal = true, includeBP = true, includeQuestions = true, includeResponses = false
  var profileOpen = false, settings = false, showArchive = false, switchPerson = false, importReport = false
  var snapshot = ""
  var pending = ""
  var preference: WritableKeyPath<Patient, Bool>?
  var preferenceValue = false
  var chosenSupport: Support?

  var slot = "15:00"
  var reading: Reading?
  var editing = ""
  var lastMessage = ""

  func summary(_ p: Patient) -> String {
    var parts = ["Demo PAT-\(p.person.code) · \(p.today.careDate)."]
    if includeGoal { parts.append("My goal is to \(p.goal).") }
    if includeQuestions { parts += [p.concern, p.question].filter { !$0.isEmpty } }
    if includeBP {
      if p.person == .sarah {
        parts.append("Plan v" + String(p.plan) + " · reviewed and home data separate.")
        if let flag = p.flaggedBP {
          parts.append(flag.display + " · context unclear, excluded from trend, GP review open.")
        }
      }
      parts += p.readings.map {
        "\($0.home ? "Home" : "Clinic") BP \($0.display) on \($0.date.careDate)."
      }
    }
    if includeResponses {
      parts.append(
        "\(p.episodes.filter(\.delivered).count) supports delivered, \(p.episodes.filter{$0.result == "Completed"}.count) reported complete."
      )
    }
    return parts.joined(separator: " ")
  }

  mutating func open(_ destination: Topic) {
    topic = destination
    page = 0
    response = ""
    pending = ""
    editing = ""
    reading = nil
    lastMessage = ""
  }
  mutating func send(_ input: String, patient p: inout Patient) {
    let initialTopic = topic
    let initialMeal = p.meal
    let initialHold = p.sessionHeld
    let initialBooking = p.booking
    let privateEntry = editing == "journal" || topic == .luma || input.lowercased().contains("luma")
    process(input, patient: &p)
    if !initialHold && p.sessionHeld {
      open(.today)
    } else if initialMeal.isEmpty && !p.meal.isEmpty {
      open(.today)
      response =
        "I’ve planned your " + p.meal.lowercased() + ". I’ll check in about lunch in 30 minutes."
    } else if initialBooking == nil && p.booking != nil {
      open(.today)
      response = "I’ll check back about the pending booking in a minute."
    } else if initialTopic == .today && !initialMeal.isEmpty && p.meal.isEmpty {
      open(.today)
      response = "Thanks for letting me know."
    }
    if !privateEntry && topic != .luma && !input.isEmpty {
      var log = p.conversation ?? []
      log.append(.init(fromPatient: true, text: input))
      let result =
        response.isEmpty ? (topic.module?.rawValue ?? topic.rawValue.capitalized) : response
      log.append(.init(fromPatient: false, text: result))
      p.conversation = log
    }
  }
  mutating func process(_ input: String, patient p: inout Patient) {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    let lower = text.lowercased()
    func has(_ words: String...) -> Bool { words.contains(where: lower.contains) }
    let yes = ["yes", "confirm", "approve", "确认", "同意", "okay", "ok"].contains(lower)
    if pending.isEmpty && editing.isEmpty && respondToPrompt(lower, patient: &p) { return }
    if ["cancel", "no", "取消", "算了"].contains(lower) {
      open(topic)
      return
    }
    if !editing.isEmpty {
      switch editing {
      case "invite":
        editing = ""
        guard text.uppercased() == "CARE-" + p.person.code else {
          response = "Invitation does not match."
          return
        }
        p.linked = true
        response = "Connected to the demo clinic."
        return
      case "goal": p.goal = text
      case "barrier": p.barrier = text
      case "question": p.question = text
      case "concern": p.concern = text
      case "journal":
        guard p.active, p.enabled.contains(.luma) else {
          open(.plan)
          return
        }
        p.journal = text
      default: break
      }
      editing = ""
      response = "Saved."
      return
    }
    if yes && !pending.isEmpty {
      let action = pending
      pending = ""
      switch action {
      case "schedule":
        guard p.person == .sarah, p.active, p.enabled.contains(.health), p.plan == 1,
          p.stage.rawValue < 2
        else { return }
        p.bpAgreement = true
        p.record("Agreed MP-SAR-01 · demo cuff")
        open(.today)
      case "follow":
        guard p.canFollowLab, p.labTrace == nil else {
          response = "Not sent. Check sharing and clinic access."
          return
        }
        p.labTrace = .waiting
        p.record("Demo HbA1c follow-up · receipt unknown")
        open(.today)
      case "permission":
        if let preference { p[keyPath: preference] = preferenceValue }
        self.preference = nil
        p.refreshProgramme()
        response = "Preference saved."
      case "module":
        guard !p.agreed, let chosenSupport else {
          response = "Withdraw the current agreement first."
          return
        }
        if preferenceValue {
          p.enabled.insert(chosenSupport)
        } else {
          p.enabled.remove(chosenSupport)
        }
        response = "Preference saved."
      case "agree":
        guard p.plan > 0, !p.agreed, !p.enabled.isEmpty else {
          response = "Choose a support first."
          return
        }
        p.personal = true
        p.agree()
        p.refreshProgramme()
        open(.today)
      case "reading":
        guard let reading, p.active, p.enabled.contains(.health), reading.date <= p.today else {
          return
        }
        p.readings.append(reading)
        p.delivery(.health, result: "Completed")
        p.record("Home BP · " + reading.display)
        self.reading = nil
        response = "Saved · " + reading.display
      case "book":
        guard p.calendar, p.active, p.enabled.contains(.assistant), p.booking == nil else {
          response = "Booking unavailable."
          return
        }
        p.submitCalendar(slot: slot)
        p.nextCheck = Date().addingTimeInterval(60)
        response = "Sent. Check the provider receipt."
      case "share":
        guard p.linked, p.sharing, summary(p) == snapshot else {
          open(.visits)
          return
        }
        p.sharedBundles.append(snapshot)
        p.shareStatus = "Received by demo clinic · staff acceptance pending"
        p.record("Shared visit summary")
        open(.visits)
      case "withdraw":
        p.bpAgreement = nil
        p.agreed = false
        p.booking = nil
        p.step = 0
        p.record("Withdrew agreement")
        open(.plan)
      case "next visit":
        if p.plan == 1 { p.receivePlan() }
        open(.plan)
      case "calendar":
        p.calendar = true
        p.refreshProgramme()
        response = "Demo calendar enabled."
      case "allergy":
        p.allergyReviewed = true
        response = ""
      case "reduce":
        p.lessBurden = true
        p.revise("Lower stress with fewer tasks today")
        response = "I’ll simplify today."
      default: break
      }
      return
    }
    pending = ""
    response = ""
    reading = nil
    if ["connect clinic", "link clinic", "连接诊所"].contains(lower) {
      editing = "invite"
      response = "Enter demo invitation CARE-" + p.person.code
      return
    }
    if ["disconnect clinic", "断开诊所"].contains(lower) {
      p.linked = false
      p.sharing = false
      response = "Disconnected."
      return
    }
    let permissions: [String: WritableKeyPath<Patient, Bool>] = [
      "voice": \.voice, "research": \.research, "sharing": \.sharing, "calendar": \.calendar,
      "personal support": \.personal,
    ]
    for (name, key) in permissions where lower == "enable " + name || lower == "disable " + name {
      preference = key
      preferenceValue = lower.hasPrefix("enable")
      pending = "permission"
      response = text + "?"
      return
    }
    for module in Support.allCases
    where lower == "enable " + module.rawValue.lowercased()
      || lower == "disable " + module.rawValue.lowercased()
    {
      chosenSupport = module
      preferenceValue = lower.hasPrefix("enable")
      pending = "module"
      response = text + "?"
      return
    }
    if has("switch patient", "switch profile", "切换用户") {
      switchPerson = true
      return
    }
    if has("upload", "attach report", "上传") {
      importReport = true
      settings = true
      return
    }
    if has("chat history", "对话记录") {
      showArchive = true
      return
    }
    if has("talk", "chat", "聊天") {
      open(.chat)
      return
    }
    if has("profile", "my records", "个人资料", "病历", "档案") {
      profileOpen = true
      return
    }
    if has(
      "settings", "preferences", "permission", "upload", "switch patient", "设置",
      "上传", "权限")
    {
      settings = true
      return
    }
    if has("change goal", "set my goal", "修改目标", "edit goal") {
      editing = "goal"
      response = "What matters most to you?"
      return
    }
    if has("barrier", "困难") {
      editing = "barrier"
      response = "What gets in the way?"
      return
    }
    if has("enable calendar", "开启日历") {
      pending = "calendar"
      response = "Use demo calendar availability?"
      return
    }
    if !p.onboarded {
      if lower != "continue" && lower != "继续" { p.goal = text }
      p.onboarded = true
      p.record("Confirmed personal goal")
      p.refreshProgramme()
      open(.plan)
      return
    }
    if has("withdraw", "撤回计划") {
      pending = "withdraw"
      response = "Withdraw daily support?"
      return
    }
    if has("next visit", "下次就诊") {
      open(.visits)
      return
    }
    if p.person == .sarah && ["next demo", "下一阶段", "second visit", "第二次就诊"].contains(lower) {
      p.advanceSarah()
      measured = p.today
      open(p.agreed ? .today : .plan)
      return
    }
    if p.person == .sarah
      && [
        "review schedule", "测量计划", "view trend", "查看趋势", "view results", "查看结果", "review follow-up",
        "跟进化验", "check delivery", "查看回执", "stop measurements", "停止测量",
      ].contains(lower)
    {
      processEvidence(lower, patient: &p)
      return
    }
    if ["second visit", "第二次就诊"].contains(lower) {
      pending = "next visit"
      response = "Load the second demo visit and retire this plan?"
      return
    }
    if has("agree", "accept plan", "同意计划", "开始计划") && !has("don't", "disagree", "不同意") {
      open(.plan)
      pending = "agree"
      response = "Start this plan with personal support?"
      return
    }
    if has("pause support", "暂停支持") {
      p.paused = true
      open(.today)
      return
    }
    if has("resume support", "恢复支持") {
      p.paused = false
      p.refreshProgramme()
      open(.today)
      return
    }
    if has("quiet", "静音") {
      p.quiet = true
      open(.today)
      return
    }
    if has("unmute", "恢复提醒") {
      p.quiet = false
      p.refreshProgramme()
      open(.today)
      return
    }
    if has("history", "timeline", "时间线", "历史") {
      open(.history)
      return
    }
    if has("home readings", "clinic readings", "家庭血压", "诊所血压") {
      open(.progress)
      home = has("home", "家庭")
      return
    }
    if has("simplify today", "restore schedule", "减负") { open(.luma) }
    if ["my care", "我的照护"].contains(lower) {
      open(.plan)
      return
    }
    if has("my health", "我的健康", "progress", "trend", "进度", "趋势") {
      open(.progress)
      return
    }
    if ["today", "what’s next?", "what's next?", "what’s next", "what's next", "今天", "下一步"]
      .contains(lower) && !(topic == .motion && p.step > 0)
    {
      open(.today)
      return
    }
    if has("plan", "计划") && !has("lunch", "meal", "meeting", "加班", "午餐") {
      open(.plan)
      return
    }
    if has("delivered summary", "上次摘要") {
      open(.summary)
      snapshot = p.sharedBundles.last ?? "No shared summary yet."
      return
    }
    if has("simulate nurse", "模拟护士") && p.linked && p.sharing && p.shareStatus.contains("pending") {
      p.shareStatus = "Emily accepted · review outstanding"
      p.record(p.shareStatus)
      open(.visits)
      return
    }
    if has("question", "ask my gp", "提问", "问医生", "concern", "症状") {
      open(.visits)
      editing = has("concern", "症状") ? "concern" : "question"
      response = "What should your GP know?"
      return
    }
    if has("exclude", "include", "不分享", "加入摘要") {
      let on = has("include", "加入摘要")
      if has("pressure", "bp", "血压") { includeBP = on }
      if has("goal", "目标") { includeGoal = on }
      if has("notes", "问题") { includeQuestions = on }
      if has("responses", "反馈") { includeResponses = on }
      open(.visits)
      return
    }
    if has("share", "summary", "export", "摘要", "分享", "导出") {
      open(.summary)
      snapshot = summary(p)
      if p.linked && p.sharing && !has("export", "导出") {
        pending = "share"
      } else {
        response = "Manual export"
      }
      return
    }
    if has("visit", "clinic", "复诊", "就诊") {
      open(.visits)
      return
    }
    if has("meeting", "missed lunch", "tired", "加班", "会议", "累了") && p.active
      && !has("pain", "discomfort", "不适", "疼")
    {
      p.revise(text)
      open(.chat)
      response = p.adjustment
      lastMessage = text
      return
    }
    let pair = lower.replacingOccurrences(of: " over ", with: "/").replacingOccurrences(
      of: "比", with: "/"
    ).split(whereSeparator: { !$0.isNumber && $0 != "/" }).first { $0.contains("/") }
    if has("pressure", "bp", "reading", "血压", "skip measurement", "health support") || pair != nil {
      open(.health)
    } else if has("book", "预约", "回执", "receipt") {
      open(.assistant)
    } else if has(
      "meal", "food", "lunch", "i ate", "packed", "travel box", "nutrition", "午餐", "吃", "饮食",
      "allergy", "grain", "takeaway")
    {
      open(.food)
    } else if has("exercise", "activity", "session", "运动", "活动", "不适", "discomfort") {
      open(.motion)
    } else if has("luma", "journal", "sleep", "stress", "睡眠", "压力", "日记") {
      open(.luma)
    } else if !has("restore schedule")
      && has("calendar", "book", "schedule", "receipt", "日历", "预约", "回执")
    {
      open(.assistant)
    }
    guard let module = topic.module else {
      response = "Try “Show my plan” or “Log BP 128/82”."
      return
    }
    guard p.active, p.enabled.contains(module) else {
      open(.plan)
      response = "Check your support preferences."
      return
    }
    switch module {
    case .health:
      if let pair {
        let values = pair.split(separator: "/", omittingEmptySubsequences: false)
        guard values.count == 2, let s = Int(values[0]), let d = Int(values[1]), s > d, d > 0,
          s < 1000
        else {
          response = "Check the two numbers."
          return
        }
        reading = Reading(
          systolic: s, diastolic: d, date: min(measured, p.today), home: true,
          method: "Home cuff · patient reported")
        pending = "reading"
        response = "Save \(s)/\(d) mmHg at home?"
      } else if has("skip", "跳过") {
        p.delivery(.health, result: "Declined")
        response = "Skipped."
      } else {
        response =
          p.readings.filter(\.home).max(by: { $0.date < $1.date }).map {
            "\($0.display) · \($0.date.careDate)"
          } ?? "Enter a reading like 128/82."
      }
    case .food:
      if !p.allergyReviewed {
        pending = "allergy"
        response = "Have you reviewed demo allergies and dietary restrictions?"
        return
      }
      if has("decline", "skip", "不吃", "拒绝", "没吃", "did not eat", "didn’t eat") {
        p.nextCheck = nil
        p.meal = ""
        p.delivery(.food, result: "Declined")
        response = "Skipped."
      } else if (lower.split(separator: " ").contains("ate") || has("吃了", "吃完", "finished my meal"))
        && !has("haven’t", "not", "没")
      {
        guard !p.meal.isEmpty else {
          response = "Which meal did you have?"
          return
        }
        p.eaten = p.meal
        p.nextCheck = nil
        p.meal = ""
        p.delivery(.food, result: "Completed")
        p.record("Reported eating " + p.eaten)
        response = "Recorded · " + p.eaten
      } else if has("packed", "travel box", "grain", "takeaway", "打包", "外卖") {
        p.meal =
          has("takeaway", "外卖")
          ? "Ready-made lunch box" : p.person == .sarah ? "Travel lunch box" : "Packed grain bowl"
        p.delivery(.food)
        p.nextCheck = Date().addingTimeInterval(1800)
        response =
          p.meal == "Packed grain bowl"
          ? "Pack grains, vegetables and your reviewed protein." : "Pick up during your next break."
      }
    case .motion:
      guard !p.sessionHeld else {
        response = "On hold for clinician review."
        return
      }
      if has("discomfort", "pain", "不适", "疼") && !has("no pain", "no discomfort", "没有不适", "不疼") {
        p.step = 0
        p.sessionHeld = true
        p.reviewSeen = false
        p.delivery(.motion, result: "Discomfort")
        p.record("Activity held for review")
        p.question += " Please review my discomfort during activity."
        p.refreshProgramme()
        response = "Stopped. Added a question for your GP."
      } else if has("stop", "停止") && p.step > 0 {
        p.step = 0
        p.delivery(.motion, result: "Stopped")
        response = "Stopped."
      } else if has("start", "开始") && p.step == 0 {
        p.step = 1
        p.activityPaused = false
        p.delivery(.motion)
        p.record("Delivered activity step 1")
      } else if has("pause", "暂停") && p.step > 0 {
        p.activityPaused = true
      } else if has("resume", "继续") {
        p.activityPaused = false
      } else if !p.activityPaused && p.step > 0 {
        if has("next", "下一步", "下一项") && p.step < 3 {
          p.step += 1
          p.record("Delivered activity step \(p.step)")
        } else if p.step == 3 && ["comfortable", "tiring", "轻松", "疲劳"].contains(lower) {
          p.step = 0
          p.delivery(.motion, result: "Completed")
          p.record("Session completed · " + text)
          response = "Session saved."
        }
      }
    case .luma:
      if has("read journal", "查看日记") {
        response = p.journal.isEmpty ? "No private note yet." : p.journal
      } else if has("journal", "日记") {
        editing = "journal"
        response = "What would you like to keep private?"
      } else if has("restore schedule", "取消减负") {
        p.lessBurden = false
        if p.context == "Lower stress with fewer tasks today" {
          p.adjustment = ""
          p.context = ""
        }
        response = "Schedule restored."
      } else if has("simplify", "减负") {
        pending = "reduce"
        response = "Tell your coordinator to lighten today?"
      } else if has("tried", "试过") {
        p.delivery(.luma, result: "Completed")
        response = "Check-in saved."
      }
    case .assistant:
      if has("receipt", "回执") {
        p.reconcileCalendar()
        if p.booking?.confirmed == true && p.meal.isEmpty { p.nextCheck = nil }
        response = p.booking?.confirmed == true ? "Confirmed." : "No confirmed receipt."
      } else if !p.calendar {
        pending = "calendar"
        response = "Use demo calendar availability?"
      } else if let time = ["12:30", "15:00", "17:30"].first(where: lower.contains),
        p.booking == nil
      {
        slot = time
        pending = "book"
        response = "Demo calendar · activity break at \(time) Sydney · $0. Share title and time?"
      }
    }
  }
}
