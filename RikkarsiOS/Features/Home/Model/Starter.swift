import Foundation

struct Starter {
  let name: String
  let detail: String
  let symbol: String
  let prompt: String

  init(_ name: String, _ detail: String, _ symbol: String, _ prompt: String) {
    self.name = name
    self.detail = detail
    self.symbol = symbol
    self.prompt = prompt
  }

  static let suggestions = [
    Starter("润色文字", "让表达更自然", "pencil.and.outline", "请保留原意，让下面这段话更简洁自然。给我正式和轻松两个版本。\n\n"),
    Starter("提炼要点", "整理长文和笔记", "doc.text", "请将以下内容整理成一句话摘要、关键结论和待办清单。缺失的信息请标明。\n\n"),
    Starter("学习新知", "用例子讲清概念", "lightbulb", "请先用生活中的例子解释这个概念，再出一道题让我检验理解。\n\n"),
    Starter("旅行规划", "定制每日行程", "airplane", "请先问我目的地、出行日期、预算和偏好，再安排每天的行程和交通方式。"),
    Starter("中英互译", "保留语气和格式", "character.book.closed", "请在中文和英文之间翻译以下内容，保留语气和原来的段落。\n\n"),
    Starter("写邮件", "组织清晰的回复", "envelope", "请根据以下要点写一封简短礼貌的邮件，包含主题、正文和下一步安排。\n\n"),
    Starter("做决定", "对比选择与取舍", "scale.3d", "请比较下面几个方案的收益、风险和成本，指出哪些信息可能改变结论。\n\n"),
    Starter("灵感发散", "探索不同的思路", "sparkles", "围绕以下主题提出五个方向不同的创意，并给出各自最容易尝试的第一步。\n\n"),
    Starter("拆解任务", "从目标到行动", "checklist", "帮我把这个目标拆成可以执行的小任务，按优先级排序，并估算每一步的耗时。\n\n"),
    Starter("模拟面试", "一问一答练习", "person.2", "请模拟一场面试。先询问我应聘的岗位和经验，每次只提一个问题，根据我的回答给出反馈。"),
    Starter("阅读代码", "梳理逻辑与用法", "chevron.left.forwardslash.chevron.right", "请说明这段代码的作用、输入和输出，再用一个具体例子逐步演示。\n\n"),
    Starter("下厨灵感", "用手边食材做饭", "fork.knife", "根据我现有的食材推荐三道简单的菜，写出用量、步骤和大致耗时。\n\n"),
  ]
}
