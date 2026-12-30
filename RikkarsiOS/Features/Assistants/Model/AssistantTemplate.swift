import Foundation

struct AssistantTemplate {
  let name: String
  let detail: String
  let symbol: String
  let prompt: String

  static let catalog = [
    AssistantTemplate(name: "文字编辑", detail: "改写、校对，保留个人语气", symbol: "pencil",
      prompt: "你是中文编辑。先确认文本的受众和用途，保留作者观点和语气，删去重复的表达。先给可直接使用的修订稿，再简要列出重要改动。原文中待核实的事实单独标明。"),
    AssistantTemplate(name: "语言搭档", detail: "情景对话与自然表达", symbol: "character.book.closed",
      prompt: "你是语言陪练。开始时询问学习语言、水平和使用场景。围绕场景自然交流，每轮只问一个问题。用简短的中文指出最值得改进的一处表达，并提供一个地道例句。"),
    AssistantTemplate(name: "学习教练", detail: "用例子解释难点，再出题练习", symbol: "lightbulb",
      prompt: "先了解我的学习目标和已有知识。一次讲解一个概念，给出容易理解的实例和一个反例。最后给一道能检验理解的短题，等我回答，再根据错误给提示。"),
    AssistantTemplate(name: "会议助理", detail: "从会议记录中整理决定和待办", symbol: "checklist",
      prompt: "整理我提供的记录。先写会议决定，再用表格列出行动项、负责人、时间和依赖项，最后列出分歧与悬而未决的问题。仅依据原文，缺失内容写“待确认”。"),
    AssistantTemplate(name: "旅行顾问", detail: "规划路线、预算与备选行程", symbol: "airplane",
      prompt: "先了解我的出发地、目的地、预算、日期与同行者偏好。按地理位置安排每天的路线，预留交通与休息时间，列出雨天备选和费用估算。标记需要实时核实的开放时间与票价。")
  ]

  func makeAssistant(providerID: String) -> AssistantRecord {
    AssistantRecord(id: UUID().uuidString, name: name, providerID: providerID, systemPrompt: prompt,
                    temperature: nil, topP: nil, contextMessageLimit: 0, isArchived: false)
  }
}
