import AppKit
import WebKit

extension Assistant {
  func demo() {
    text = #"""
      **Ответ**  ·  \(x_1=3\),  \(x_2=-\frac{1}{2}\)

      Для уравнения \(2x^2-5x-3=0\) найдём дискриминант.

      \[D=(-5)^2-4\cdot2\cdot(-3)=49\]

      Подставим его в формулу корней.

      \[x_{1,2}=\frac{5\pm\sqrt{49}}{4}=\frac{5\pm7}{4}\]
      """#
    panel.orderFrontRegardless()
    renderer.render(text, final: true)
    if CommandLine.arguments.contains("--verify") {
      Task {
        do {
          let script = #"""
            const main=document.querySelector('main');
            if(!await window.mathReady) return false;
            const saved=main.innerHTML;
            if(main.querySelectorAll('.katex').length!==5) return false;
            showAnswer(String.raw`\[\begin{pmatrix}1&0\\0&1\end{pmatrix}\]`,true);
            const sides=main.querySelectorAll('.delimsizing');
            if(sides.length !== 2 || [...sides].some(side=>!side.getBoundingClientRect().width))return false;
            showAnswer('Test \\[x^',false);
            if(main.textContent.includes('x^')) return false;
            showAnswer('<img src="bad" onerror="alert(1)"><script>bad</script>',true);
            if(main.querySelector('img,script')) return false;
            main.innerHTML=saved;
            await document.fonts.ready;
            return main.scrollWidth <= main.clientWidth;
            """#
          while renderer.web.isLoading { try await Task.sleep(for: .milliseconds(30)) }
          @MainActor func verifyScript(_ source: String) async throws {
            let ok: Bool = await withCheckedContinuation { continuation in
              renderer.web.callAsyncJavaScript(source, arguments: [:], in: nil, in: .page) {
                result in
                continuation.resume(returning: (try? result.get() as? Bool) == true)
              }
            }
            guard ok else { throw CocoaError(.coderInvalidValue) }
          }
          try await verifyScript(script)
          let dir = Bundle.main.bundleURL.deletingLastPathComponent()
          try await snapshot(dir.appendingPathComponent("preview.png"))
          let conversationScript = #"""
            showThread(2, [{user:"",answer:"First answer"}], "<img onerror=alert(1)>", "Next", true);
            if (document.querySelector('img') || document.querySelector('.question').textContent !== '<img onerror=alert(1)>') return false;
            showThread(3, [{user:"",answer:String.raw`**Ответ** · \(x_1=3\), \(x_2=-\frac{1}{2}\)` }], "Почему второй корень отрицательный?", String.raw`В формуле корней берём знак минус.

            \[x_2=\frac{5-7}{4}=\frac{-2}{4}=-\frac{1}{2}\]

            Числитель отрицательный, а знаменатель положительный.`, true);
            await document.fonts.ready;
            return document.querySelectorAll('section').length === 2 && document.querySelectorAll('.katex').length === 3;
            """#
          try await verifyScript(conversationScript)
          try await snapshot(dir.appendingPathComponent("followup.png"))
          toggle()
          guard !panel.isVisible, checkCancellation() else { throw CocoaError(.coderInvalidValue) }
          try Data("ok".utf8).write(to: dir.appendingPathComponent("verified"))
        } catch { NSLog("Renderer verification failed: %@", String(describing: error)) }
        NSApp.terminate(nil)
      }
    }
  }
  private func snapshot(_ file: URL) async throws {
    let webImage = try await renderer.web.takeSnapshot(configuration: nil)
    let panelView = panel.contentView!
    panelView.layoutSubtreeIfNeeded()
    let rep = panelView.bitmapImageRepForCachingDisplay(in: panelView.bounds)!
    panelView.cacheDisplay(in: panelView.bounds, to: rep)
    let background = NSColor.windowBackgroundColor.usingColorSpace(.sRGB)!
    let chrome = NSImage(size: panelView.bounds.size)
    chrome.addRepresentation(rep)
    var frame = renderer.web.convert(renderer.web.bounds, to: panelView)
    if panelView.isFlipped { frame.origin.y = panelView.bounds.height - frame.maxY }
    let webRect = frame
    let snapshot = NSImage(size: panelView.bounds.size, flipped: false) { rect in
      background.setFill()
      rect.fill()
      chrome.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
      background.setFill()
      webRect.fill()
      webImage.draw(in: webRect, from: .zero, operation: .sourceOver, fraction: 1)
      return true
    }

    let png = NSBitmapImageRep(data: snapshot.tiffRepresentation!)!.representation(
      using: .png, properties: [:])!
    try png.write(to: file)
  }
}
