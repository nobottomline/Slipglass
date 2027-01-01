import AppKit
import SlipglassCore
import PDFKit
import WebKit

@MainActor func probeShortcuts() -> Never { exit(2) }

// This QA target never registers hotkeys, captures the display or reads user files.
extension Assistant {
  func runSetupChecks() {
    let directory = Bundle.main.bundleURL.deletingLastPathComponent()
    let course = directory.appendingPathComponent("Field notes", isDirectory: true)
    let report = directory.appendingPathComponent("report")
    Task { @MainActor in
      var stage = "fixture"
      defer {
        try? Data(stage.utf8).write(to: report)
        RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
      }
      do {
        let failure = CocoaError(.coderInvalidValue)
        @MainActor func wait(_ label: String, until: @MainActor () async -> Bool) async throws {
          stage = label
          let deadline =
            ContinuousClock.now
            + .seconds(["finish", "read course before steering"].contains(label) ? 150 : 30)
          try? Data(label.utf8).write(to: report)
          while !(await until()) {
            if ContinuousClock.now > deadline { throw failure }
            try await Task.sleep(for: .milliseconds(60))
          }
        }
        @MainActor func js(_ code: String) async -> Bool {
          await withCheckedContinuation { completion in
            panelBridge.web.callAsyncJavaScript(code, arguments: [:], in: nil, in: .page) { result in
              completion.resume(returning: (try? result.get() as? Bool) == true)
            }
          }
        }
        try FileManager.default.createDirectory(at: course, withIntermediateDirectories: false)
        let pdf = PDFDocument()
        for (label, rule) in [
          ("Original rule", "K = 4x + y"), ("Revised rule", "K = 7x - 2y + 13"),
        ] {
          let image = NSImage(size: NSSize(width: 780, height: 460), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            for (str, y, size) in [("Kestrel score", 320, 54), (label, 239, 38), (rule, 112, 46)] {
              (str as NSString).draw(
                at: NSPoint(x: 60, y: y),
                withAttributes: [
                  .font: NSFont.systemFont(ofSize: CGFloat(size)), .foregroundColor: NSColor.black,
                ])
            }
            return true
          }
          guard let page = PDFPage(image: image) else { throw failure }
          pdf.insert(page, at: pdf.pageCount)
        }
        guard pdf.write(to: course.appendingPathComponent("Scoring rules.pdf")) else {
          throw failure
        }

        var opts = Settings()
        opts.instructions = """
          In English, give a short answer using display math. Actually verify the score by running
          python3 via run_bash. Separately use web search for the Python math module documentation
          and include an HTTPS Markdown link to docs.python.org at the end.
          Also draw the line for the revised rule as a function of x with y fixed at 4.
          Include a plot block with the point (5,40) and a range that displays it.
          """
        opts.webSearch = true
        settings = opts
        canResearch = true
        panel.appearance = NSAppearance(named: .aqua)
        panel.present()
        let quickWidth = panel.frame.width
        let query = "Find the Kestrel score for x = 5 and y = 4 using the revised rule."
        let baseline =
          "I need the revised scoring rule to calculate the result. Can you share the formula?"
        setStudyFixture(query, baseline)
        draft = "Check the units"
        try await wait("quick action") {
          await js("return !!document.querySelector('[data-pane=\"quick\"] .research:enabled')")
        }
        guard
          await js(
            "document.querySelector('[data-pane=\"quick\"] .research').click(); return true"),
          let side = research, side.anchor == 0
        else { throw failure }
        try await wait("research UI") {
          await js(
            "return !!document.querySelector('[data-pane=\"research\"] .choose') && innerWidth >= 674 && !!document.querySelector('[data-pane=\"research\"] .context')"
          )
        }
        try await snapshot(directory.appendingPathComponent("research-start.png"))
        let empty = directory.appendingPathComponent("Empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: false)
        side.load(empty)
        try await wait("index failure") { !side.running }
        guard side.state.phase == "blocked", !side.state.web,
          await js(
            "return !await window.webkit.messageHandlers.slipglassPanel.postMessage({type:'research.send',text:'test'})"
          )
        else { throw failure }
        side.load(course)
        side.stop()
        guard side.state.phase == "blocked", !side.state.web else { throw failure }
        side.load(course)
        try await wait("course index") { !side.running }
        guard !side.state.folder.isEmpty, side.state.web else { throw failure }
        try await wait("course controls") {
          await js(
            "return !!document.querySelector('[data-pane=\"research\"] .folder') && !!document.querySelector('[data-pane=\"research\"] [data-testid=\"send\"]:enabled')"
          )
        }
        stage = "send"
        guard
          await js(
            "document.querySelector('[data-pane=\"research\"] [data-testid=\"send\"]').click(); return true"
          )
        else {
          throw failure
        }
        try await wait("run") { !side.state.messages.isEmpty || !side.state.error.isEmpty }
        try await wait("read course before steering") {
          side.state.messages.first?.sources.contains(where: { $0.page == 2 }) == true
        }
        try await wait("running Research shows Stop in place of Send") {
          await js(
            "return !!document.querySelector('[data-pane=\"research\"] [aria-label=\"Stop\"]:enabled') && !document.querySelector('[data-pane=\"research\"] [data-testid=\"send\"]')"
          )
        }
        let turnToken = side.turnToken
        let clarification =
          "Keep all requirements and include the exact label CHECK-007 in the answer."
        guard side.running, let active = side.state.messages.first,
          await js(
            """
            const field = document.querySelector('[data-pane="research"] textarea')
            Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(field,'\(clarification)')
            field.dispatchEvent(new Event('input',{bubbles:true}))
            return true
            """)
        else { throw failure }
        try await wait("live steer replaces Stop") {
          await js(
            "return !!document.querySelector('[data-pane=\"research\"] [aria-label=\"Steer\"]:enabled') && !document.querySelector('[data-pane=\"research\"] [aria-label=\"Stop\"]')"
          )
        }
        guard
          await js(
            "document.querySelector('[data-pane=\"research\"] [aria-label=\"Steer\"]').click();return true")
        else { throw failure }
        try await wait("clarified question with prior evidence") {
          guard let message = side.state.messages.first else { return false }
          return message.id == active.id && message.question == clarification
            && message.steps.starts(with: active.steps)
            && message.sources.contains(where: { $0.page == 2 })
        }
        try await wait("finish") { !side.running }
        guard side.turnToken == turnToken, let first = side.state.messages.first,
          first.answer.contains("40"),
          first.answer.contains("CHECK-007"), side.state.messages.count == 1,
          first.steps.contains(where: { $0.hasPrefix("Ran Bash · Python 3") }),
          first.steps.contains("Searched the web"),
          first.sources.contains(where: { $0.page == 2 }), !first.incomplete, history.count == 1,
          history.first?.answer == baseline, draft == "Check the units"
        else { throw failure }
        try await wait("evidence") {
          await js(
            """
            await document.fonts.ready;
            const r = document.querySelector('[data-pane="research"]');
            return !!r.querySelector('.sources button') && !!r.querySelector('.cite')
              && !!r.querySelector('article a[href^="https://docs.python.org/"]')
              && !!r.querySelector('.katex') && !r.querySelector('.unrendered')
              && r.querySelector('article .function-plot')?.clientWidth > 200
              && !!r.querySelector('article .function-plot .curve')
              && !!r.querySelector('article .function-plot circle')
              && document.documentElement.scrollWidth <= innerWidth;
            """)
        }
        try await snapshot(directory.appendingPathComponent("research.png"))
        guard
          await js(
            """
            const r = document.querySelector('[data-pane="research"]');
            r.querySelector('.work').click();
            [...r.querySelectorAll('.sources button')].find(b=>b.textContent.includes('p. 2')).click();
            return true
            """)
        else { throw failure }
        try await wait("open scanned image") {
          await js(
            """
            const image = document.querySelector('.paper canvas')
            if (!image || image.width < 1000) return false
            const canvas = document.createElement('canvas')
            const ctx = canvas.getContext('2d')
            ctx.drawImage(image, 0, 0, 300, 150)
            return ctx.getImageData(0,0,300,150).data.filter((n,i)=>i%4===0 && n<140).length > 80
            """)
        }
        try await wait("visible page") {
          guard let image = try? await panelBridge.web.takeSnapshot(configuration: nil),
            let bytes = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: bytes)
          else { return false }
          var ink = 0
          for y in stride(from: 75, to: min(285, bitmap.pixelsHigh), by: 3) {
            for x in stride(from: 25, to: min(335, bitmap.pixelsWide), by: 3) {
              if let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                pixel.redComponent < 0.5
              {
                ink += 1
              }
            }
          }
          return ink > 50
        }
        try await snapshot(directory.appendingPathComponent("research-page.png"))
        guard
          await js(
            "document.querySelector('[aria-label=\"Back to Research\"]').click();return true")
        else {
          throw failure
        }
        try await wait("return") {
          await js(
            "return !document.querySelector('[data-testid=\"page-viewer\"]') && !!document.querySelector('[data-testid=\"steps\"]')"
          )
        }
        stage = "refuse unknown page"
        guard
          await js(
            "return !await window.webkit.messageHandlers.slipglassPanel.postMessage({type:'research.openPage',index:0,key:'D99:8'})"
          )
        else { throw failure }
        panel.appearance = NSAppearance(named: .darkAqua)
        try await wait("dark") {
          await js("return matchMedia('(prefers-color-scheme: dark)').matches")
        }
        try await snapshot(directory.appendingPathComponent("research-dark.png"))
        let compactSize = NSSize(width: 333, height: 440)
        panel.setContentSize(compactSize)
        try await wait("compact") {
          await js(
            "return innerWidth===333 && document.documentElement.scrollWidth<=333 && !!document.querySelector('[data-pane=\"research\"] .sources')"
          )
        }
        guard
          await js(
            """
            const field = document.querySelector('[data-pane="research"] textarea')
            Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(field, 'Check again')
            field.dispatchEvent(new Event('input', {bubbles:true}))
            return true
            """)
        else { throw failure }
        try await wait("submit follow-up") {
          await js(
            "return !!document.querySelector('[data-pane=\"research\"] [data-testid=\"send\"]:enabled')"
          )
        }
        guard
          await js(
            "document.querySelector('[data-pane=\"research\"] [data-testid=\"send\"]').click();return true"
          )
        else {
          throw failure
        }
        try await wait("running follow-up") { side.running }
        cancel()
        try await wait("restored research draft") {
          await js(
            "return document.querySelector('[data-pane=\"research\"] textarea').value==='Check again'"
          )
        }
        guard side.state.messages.count == 1, side.state.messages[0].answer == first.answer else {
          throw failure
        }
        toggle()
        guard !panel.isVisible, research === side else { throw failure }
        toggle()
        guard panel.isVisible,
          await js(
            "document.querySelector('[aria-label=\"Close Research\"]')?.click() || (window.webkit.messageHandlers.slipglassPanel.postMessage({type:'closeResearch'}), true); return true"
          )
        else { throw failure }
        // Closing Research restores Quick's width and preserves the user's latest height.
        let restoredSize = NSSize(width: quickWidth, height: compactSize.height)
        try await wait("dismiss") { self.research == nil && self.panel.frame.size == restoredSize }
        guard draft == "Check the units" else { throw failure }
        stage =
          "PASS research, live steering after reading a page, Bash, Python, web, course tools, scanned PDF pixels, citations, formula, dark, narrow, blocked index, cancel, hide, restore\n"
      } catch {
        stage = "FAIL " + stage + "\n"
      }
    }
  }
}
