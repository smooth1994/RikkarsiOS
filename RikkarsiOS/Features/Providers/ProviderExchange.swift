import AVFoundation
import PhotosUI
import UIKit
import Vision
import VisionKit

struct ProviderTransferItem: Codable {
  var provider: ProviderRecord
  var tags: [String]?
  var models: [String]?
  var enabled: Bool?

  init(_ item: ProviderRecord) {
    provider = item.shareable
    tags = ChatPreferences.strings("providerTags." + item.id)
    models = ChatPreferences.models(item)
    enabled = !ChatPreferences.strings("providers.disabled").contains(item.id)
  }
  func androidCode() throws -> String {
    let values = (models ?? [provider.model]).map { ["modelId": $0, "displayName": $0] }
    let obj: JSONObject = [
      "type": provider.api.rawValue.lowercased(), "name": provider.name, "enabled": enabled ?? true,
      "models": values, "tags": tags ?? [], "baseUrl": provider.shareable.baseURL,
    ]
    return "ai-provider:v1:"
      + (try JSONSerialization.data(withJSONObject: obj)).base64EncodedString()
  }
}
extension ProviderRecord {
  nonisolated var shareable: ProviderRecord {
    var copy = self
    if var url = URLComponents(string: baseURL) {
      url.user = nil
      url.password = nil
      url.query = nil
      url.fragment = nil
      copy.baseURL = url.string ?? ""
    }
    return copy
  }
}
struct ProviderTransferDocument: Codable {
  let version: Int
  let providers: [ProviderTransferItem]
  static func decode(_ data: Data) throws -> Self {
    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    let prefix = "ai-provider:v1:"
    if text.hasPrefix(prefix) {
      guard let bytes = Data(base64Encoded: String(text.dropFirst(prefix.count))),
        let obj = try JSONSerialization.jsonObject(with: bytes) as? JSONObject,
        let raw = obj["type"] as? String,
        let api = ProviderProtocol.allCases.first(where: {
          $0.rawValue.lowercased() == raw.lowercased()
        }),
        let base = obj["baseUrl"] as? String
      else { throw ProviderTransferError.invalidQRCode }
      let rows = obj["models"] as? [JSONObject] ?? []
      let models = rows.filter { (($0["type"] as? String)?.lowercased() ?? "chat") == "chat" }
        .compactMap { $0["modelId"] as? String }.filter { !$0.isEmpty }
      let p = ProviderRecord(
        id: UUID().uuidString, name: obj["name"] as? String ?? api.title, baseURL: base,
        model: models.first ?? "", createdAt: Date().timeIntervalSince1970, apiType: api.rawValue)
      var item = ProviderTransferItem(p)
      item.models = models
      item.enabled = obj["enabled"] as? Bool
      item.tags = obj["tags"] as? [String] ?? []
      return Self(version: 1, providers: [item])
    }
    let document = try JSONDecoder().decode(Self.self, from: data)
    guard document.version == 1, !document.providers.isEmpty else {
      throw ProviderTransferError.unsupportedVersion
    }
    return document
  }
}

extension ProviderSettingsViewController: DataScannerViewControllerDelegate,
  PHPickerViewControllerDelegate
{
  func scanCode() {
    guard DataScannerViewController.isSupported else {
      notice("设备不支持实时扫描，请从相册选择二维码")
      return
    }
    Task { [weak self] in
      guard let self else { return }
      guard await AVCaptureDevice.requestAccess(for: .video), DataScannerViewController.isAvailable
      else {
        notice("无法打开相机，请检查相机权限")
        return
      }
      let scanner = DataScannerViewController(
        recognizedDataTypes: [.barcode(symbologies: [.qr])], recognizesMultipleItems: false,
        isHighlightingEnabled: true)
      scanner.delegate = self
      scanner.navigationItem.rightBarButtonItem = UIBarButtonItem(
        title: "取消",
        primaryAction: UIAction { [weak scanner] _ in
          scanner?.stopScanning()
          scanner?.dismiss(animated: true)
        })
      scanner.title = "扫描二维码"
      present(UINavigationController(rootViewController: scanner), animated: true) { [weak self] in
        do { try scanner.startScanning() } catch {
          scanner.dismiss(animated: true) { self?.notice("扫描失败", error.localizedDescription) }
        }
      }
    }
  }
  func dataScanner(
    _ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
    allItems: [RecognizedItem]
  ) {
    for case .barcode(let code) in addedItems {
      guard let value = code.payloadStringValue else { continue }
      dataScanner.stopScanning()
      dataScanner.dismiss(animated: true) { [weak self] in self?.reviewImport(Data(value.utf8)) }
      return
    }
  }
  func chooseCode() {
    var config = PHPickerConfiguration()
    config.filter = .images
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    present(picker, animated: true)
  }
  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let item = results.first else { return }
    item.itemProvider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
      let bytes = (object as? UIImage)?.pngData()
      DispatchQueue.main.async {
        do { self?.reviewImport(try Self.decodeQR(bytes ?? Data())) } catch {
          self?.notice("无法识别二维码")
        }
      }
    }
  }
  static func decodeQR(_ data: Data) throws -> Data {
    let request = VNDetectBarcodesRequest()
    request.symbologies = [.qr]
    try VNImageRequestHandler(data: data).perform([request])
    guard let text = request.results?.first?.payloadStringValue else {
      throw ProviderTransferError.invalidQRCode
    }
    return Data(text.utf8)
  }
}
