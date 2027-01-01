import CoreGraphics
import Testing

@testable import SlipglassCore

@Test func selectionUsesTopLeftOfSecondaryDisplay() throws {
  let frame = CGRect(x: -1440, y: 120, width: 1440, height: 900)
  let region = try #require(ScreenInput.Region(displayID: 42, screenFrame: frame,
    from: CGPoint(x: 200, y: 320), to: CGPoint(x: 30, y: 45)))
  #expect(region.displayID == 42)
  #expect(region.screenFrame == frame)
  #expect(region.rect == CGRect(x: 30, y: 45, width: 170, height: 275))
}

@Test func selectionClipsAndRejectsAccidentalClicks() {
  let frame = CGRect(x: 0, y: 0, width: 400, height: 300)
  func crop(_ start: CGPoint, _ end: CGPoint) -> CGRect? {
    ScreenInput.Region(displayID: 1, screenFrame: frame, from: start, to: end)?.rect
  }
  #expect(crop(.init(x: -5, y: 45), .init(x: 100, y: 333)) == CGRect(x: 0, y: 45, width: 100, height: 255))
  #expect(crop(.zero, .zero) == nil)
  #expect(crop(.init(x: 399, y: 30), .init(x: 590, y: 120)) == nil)
  #expect(crop(.init(x: 410, y: 20), .init(x: 520, y: 45)) == nil)
  #expect(crop(.zero, .init(x: CGFloat.infinity, y: 100)) == nil)
}

@MainActor @Test func cropKeepsPointCoordinatesWhileScalingOutput() throws {
  let frame = CGRect(x: 1440, y: -200, width: 1920, height: 1080)
  let region = try #require(ScreenInput.Region(displayID: 8, screenFrame: frame,
    from: .init(x: 40, y: 100), to: .init(x: 390, y: 300)))
  let config = try ScreenInput.configuration(size: frame.size, pixelScale: 2, region: region)
  #expect(config.sourceRect == CGRect(x: 40, y: 100, width: 350, height: 200))
  #expect(config.width == 700 && config.height == 400)
  #expect(!config.showsCursor)
  #expect(throws: AssistantError.self) {
    try ScreenInput.configuration(size: CGSize(width: 1280, height: 720), pixelScale: 2, region: region)
  }
  let full = try ScreenInput.configuration(size: frame.size, pixelScale: 2, region: nil)
  #expect(full.width == 2560 && full.height == 1440)
}
