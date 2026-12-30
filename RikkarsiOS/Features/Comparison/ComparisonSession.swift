import Foundation

/// A comparison is an isolated, text-only turn. No conversation memory or tools are shared.
@MainActor
final class ComparisonSession {
  typealias Request = (ProviderRecord, String, (String) -> Void) async throws -> ChatCompletionResult

  struct Answer {
    let model: ProviderRecord
    var text = ""
    var completion: ChatCompletionResult?
    var failure: String?
    var running: Bool { completion == nil && failure == nil }
  }

  enum Validation: LocalizedError {
    case noQuestion, modelCount, duplicate, unavailable

    var errorDescription: String? {
      switch self {
      case .noQuestion: return "请先输入问题"
      case .modelCount: return "请选择 2 至 3 个模型"
      case .duplicate: return "已选择这个模型，请换一个"
      case .unavailable: return "模型已不可用，请重新选择"
      }
    }
  }

  private let request: Request
  private var tasks: [Task<Void, Never>] = []
  private var generation = UUID()
  private(set) var answers: [Answer] = []
  private(set) var question = ""
  var running: Bool { answers.contains(where: \.running) }
  var onUpdate: ((Int) -> Void)?

  init(request: @escaping Request = { provider, prompt, delta in
    try await OpenAICompatibleClient().stream(provider: provider,
      turns: [ChatTurn(role: "user", content: prompt)], selectedModel: provider.model, onDelta: delta)
  }) {
    self.request = request
  }

  deinit { tasks.forEach { $0.cancel() } }

  static func same(_ lhs: ProviderRecord, _ rhs: ProviderRecord) -> Bool {
    lhs.id == rhs.id && lhs.model == rhs.model
  }

  func start(_ text: String, models: [ProviderRecord]) throws {
    let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !prompt.isEmpty else { throw Validation.noQuestion }
    guard (2...3).contains(models.count) else { throw Validation.modelCount }
    for (i, model) in models.enumerated() {
      guard !model.id.isEmpty, !model.model.isEmpty else { throw Validation.unavailable }
      guard !models.prefix(i).contains(where: { Self.same($0, model) }) else { throw Validation.duplicate }
    }
    stop()
    question = prompt
    answers = models.map { Answer(model: $0) }
    let token = generation
    tasks = models.enumerated().map { index, model in
      Task { [weak self, request] in
        guard !Task.isCancelled else { return }
        do {
          let result = try await request(model, prompt) { [weak self] delta in
            guard let self, self.generation == token else { return }
            self.answers[index].text += delta
            self.onUpdate?(index)
          }
          guard let self, self.generation == token else { return }
          guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw OpenAICompatibleClient.ClientError.invalidStream
          }
          self.answers[index].completion = result
          self.answers[index].text = result.text
        } catch {
          guard let self, self.generation == token else { return }
          self.answers[index].failure = error.localizedDescription
        }
        self?.onUpdate?(index)
      }
    }
  }

  func stop() {
    generation = UUID()
    tasks.forEach { $0.cancel() }
    tasks.removeAll()
    for index in answers.indices where answers[index].running {
      answers[index].failure = "已停止"
      onUpdate?(index)
    }
  }
}
