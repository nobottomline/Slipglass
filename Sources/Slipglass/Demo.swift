import AppKit
import SlipglassCore
import WebKit

extension Assistant {
  func demo() {
    text = #"""
      **Answer**  ·  \(x_1=3\),  \(x_2=-\frac{1}{2}\)

      For \(2x^2-5x-3=0\), find the discriminant.

      \[D=(-5)^2-4\cdot2\cdot(-3)=49\]

      Substitute into the quadratic formula.

      \[x_{1,2}=\frac{5\pm\sqrt{49}}{4}=\frac{5\pm7}{4}\]
      """#
    panel.orderFrontRegardless()
    if CommandLine.arguments.contains("--verify") {
      Task {
        do {
          @MainActor func evalBool(_ source: String) async -> Bool {
            await withCheckedContinuation { continuation in
              panelBridge.web.callAsyncJavaScript(source, arguments: [:], in: nil, in: .page) {
                result in
                continuation.resume(returning: (try? result.get() as? Bool) == true)
              }
            }
          }
          @MainActor func waitUntil(_ source: String) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while !(await evalBool(source)) {
              if ContinuousClock.now >= deadline { throw CocoaError(.coderInvalidValue) }
              try await Task.sleep(for: .milliseconds(30))
            }
          }
          @MainActor func verifyScript(_ source: String) async throws {
            guard await evalBool(source) else { throw CocoaError(.coderInvalidValue) }
          }

          try await waitUntil(
            """
            return !!document.querySelector('[data-pane="quick"] [data-testid="answer"] .katex');
            """)

          let dir = Bundle.main.bundleURL.deletingLastPathComponent()

          // 1. KaTeX fonts, matrix delimiters, incomplete math, XSS sanitization, overflow
          try await verifyScript(
            #"""
            if (!await window.mathReady) return false;
            await document.fonts.ready;
            const quick = document.querySelector('[data-pane="quick"]');
            const article = quick.querySelector('[data-testid="answer"]');
            if (quick.querySelectorAll('.actions button').length !== 3 || !quick.querySelector('.research')) return false;
            if (article.querySelectorAll('.katex').length !== 5) return false;
            const temp = document.createElement('div');
            temp.style.width = '360px';
            document.body.append(temp);
            try {
              window.showAnswer(String.raw`\[\begin{pmatrix}1&0\\0&1\end{pmatrix}\]`, true, temp);
              const sides = temp.querySelectorAll('.delimsizing');
              if (sides.length !== 2 || [...sides].some(side => !side.getBoundingClientRect().width)) return false;
              window.showAnswer('Test \\[x^', false, temp);
              if (temp.textContent.includes('x^')) return false;
              window.showAnswer('<img src="bad" onerror="alert(1)"><script>bad</script>', true, temp);
              if (temp.querySelector('img,script')) return false;
              window.showAnswer('It costs $20 and then $30.', true, temp);
              if (temp.querySelector('.katex') || temp.textContent.trim() !== 'It costs $20 and then $30.') return false;
            } finally {
              temp.remove();
            }
            return document.documentElement.scrollWidth <= innerWidth;
            """#)
          try await snapshot(dir.appendingPathComponent("preview.png"))

          // 2. Multi-turn conversation, XSS escaping in user bubble, follow-up & versions
          let answer1 = #"**Answer** · \(x_1=3\), \(x_2=-\frac{1}{2}\)"#
          let answer2 = #"""
            Use the minus sign in the quadratic formula.

            \[x_2=\frac{5-7}{4}=\frac{-2}{4}=-\frac{1}{2}\]

            The numerator is negative and the denominator is positive.
            """#
          history = [
            Exchange(question: .text("<img onerror=alert(1)>"), answer: answer1),
            Exchange(question: .text("Why is the second root negative?"), answer: answer2),
          ]
          publishPanel(bumpQuickRevision: true)
          try await waitUntil(
            """
            const q = document.querySelector('[data-pane="quick"]');
            const turns = q.querySelectorAll('[data-testid="turn"]');
            return turns.length === 2
              && !q.querySelector('img')
              && q.querySelector('.question')?.textContent === '<img onerror=alert(1)>'
              && q.querySelectorAll('.actions .copy').length === 2
              && q.querySelectorAll('.katex').length === 3;
            """)
          try await snapshot(dir.appendingPathComponent("followup.png"))

          Exchange.select(in: &history, at: 0, newAnswer: answer1 + "\n\nVerified.")
          publishPanel(bumpQuickRevision: true, anchor: 0)
          try await waitUntil(
            """
            const q = document.querySelector('[data-pane="quick"]');
            const prev = q.querySelector('.previous');
            const next = q.querySelector('.next');
            return prev && !prev.disabled && next && next.disabled;
            """)
          try await snapshot(dir.appendingPathComponent("versions.png"))

          // 3. Dark theme + narrow 334px check
          panel.appearance = NSAppearance(named: .darkAqua)
          panel.setContentSize(NSSize(width: 334, height: 500))
          panel.contentView?.layoutSubtreeIfNeeded()
          try await verifyScript(
            """
            const dark = matchMedia('(prefers-color-scheme: dark)');
            if (!dark.matches) await new Promise(resolve => {
              dark.addEventListener('change', resolve, {once: true});
              setTimeout(resolve, 2000);
            });
            return matchMedia('(prefers-color-scheme: dark)').matches
              && document.documentElement.scrollWidth <= innerWidth;
            """)
          try await snapshot(dir.appendingPathComponent("actions-dark.png"))

          // 4. Streaming scroll preservation (follow at bottom, hold when scrolled up, keep position on finish)
          try await verifyScript(
            """
            const thread = document.querySelector('[data-testid="quick-thread"]');
            const base = {
              layout: { researchOpen: false, researchOnLeft: false, quickInFront: true, activePane: 'quick', researchTransition: 'idle', compactWidth: null },
              research: null,
              quick: {
                revision: 100, messages: [], pendingUserText: 'Why?', pendingPreviews: [],
                streamingAnswer: '', isStreaming: true, regeneratingIndex: null, anchorIndex: -1,
                draft: '', draftRevision: 10, draftImages: [], stoppedPrompt: '', busy: true, importing: false,
                acceptsSteer: true, canSubmit: false, canResearch: true, status: 'Answering…', error: null,
                callAppName: 'Discord', captureDisplay: false, captureShortcut: '⌥A', collectShortcut: '⌥⇧A',
                collecting: false, sendingPages: false, callShortcut: '⌥S',
                providerLabel: 'Codex', modelLabel: 'gpt-6.3-astra', effortLabel: 'Low', webSearchEnabled: false, availableUpdateVersion: null, audio: null
              }
            };
            const body = 'A long paragraph with a formula $x^2+1$ and a line of explanation.\\n\\n'.repeat(28);
            const end = () => thread.scrollHeight - thread.clientHeight - thread.scrollTop;
            base.quick.streamingAnswer = body;
            window.slipglassPanel.setState(structuredClone(base));
            if (thread.scrollHeight <= thread.clientHeight * 1.5) return false;
            thread.scrollTop = thread.scrollHeight;
            window.slipglassPanel.setStreamText({ target: 'quick', revision: 100, text: body + body });
            if (Math.abs(end()) > 1) return false;
            thread.scrollTop -= 24;
            const place = thread.scrollTop;
            window.slipglassPanel.setStreamText({ target: 'quick', revision: 100, text: body + body + body });
            if (Math.abs(thread.scrollTop - place) > 1) return false;
            const topBeforeFinish = document.querySelector('[data-testid="answer"]').getBoundingClientRect().top;
            base.quick.revision = 101;
            base.quick.isStreaming = false;
            base.quick.busy = false;
            base.quick.pendingUserText = '';
            base.quick.streamingAnswer = '';
            base.quick.messages = [{ id: 'quick-0', userText: 'Why?', previews: [], answer: body + body + body, selected: 0, count: 1 }];
            window.slipglassPanel.setState(structuredClone(base));
            return Math.abs(document.querySelector('[data-testid="answer"]').getBoundingClientRect().top - topBeforeFinish) <= 1;
            """)

          // 5. Function plot grammar, security, fractional powers, zoom/reset, hover probe
          let graphJSON =
            #"{"x":[-4,6],"y":[-1,7],"curves":["exp(1/(1-x))"],"vertical":[1],"horizontal":[1],"points":[[1,0,"open"],[0,2.71828]]}"#
          history = [
            Exchange(
              question: .text(""),
              answer: "Graph of $y=e^{1/(1-x)}$\n\n```plot\n" + graphJSON
                + "\n```\n\nAsymptotes: $x=1$, $y=1$.")
          ]
          publishPanel(bumpQuickRevision: true)
          try await waitUntil("return !!document.querySelector('[data-testid=\"plot\"] .curve');")
          try await verifyScript(
            #"""
            const fence = '```plot\n';
            const graph = '{"x":[-4,6],"y":[-1,7],"curves":["exp(1/(1-x))"],"vertical":[1],"horizontal":[1],"points":[[1,0,"open"],[0,2.71828]]}';
            const temp = document.createElement('div');
            window.showAnswer(fence + graph, false, temp);
            if (temp.querySelector('svg,pre') || temp.textContent.includes('curves')) return false;
            const bad = JSON.parse(graph);
            for (const formula of ['alert(1)', 'x.constructor', 'sin(x);window.bad=1', 'x'.repeat(300), '1/0']) {
              bad.curves = [formula];
              window.showAnswer(fence + JSON.stringify(bad) + '\n```', true, temp);
              if (!temp.querySelector('.plot-error') || temp.querySelector('svg,script')) return false;
            }
            const small = window.renderPlot(JSON.stringify({x:[0.00001,0.00009],y:[1,2],curves:['1+x']}));
            if (small.querySelector('.axis') || !small.querySelector('text[y="297"]')) return false;
            const cube = window.renderPlot(JSON.stringify({x:[-8,8],y:[-3,3],curves:['x^(1/3)','cbrt(x)']}));
            if (![...cube.querySelectorAll('.curve')].every(c => c.getAttribute('d').startsWith('M43.00 233.00'))) return false;
            const smallRange = window.renderPlot(JSON.stringify({x:[-2,2],y:[-1000.5,-1000],curves:['-1000.2+x/20']}));
            const ticks = [...smallRange.querySelectorAll('text[text-anchor=end]')].map(t => t.textContent);
            if (ticks.length < 3 || new Set(ticks).size !== ticks.length) return false;
            const curves = JSON.parse(graph);
            curves.curves = ['-x^2','sin(x)','sqrt(x)','2^(-x)'];
            window.showAnswer(fence + JSON.stringify(curves) + '\n```', true, temp);
            if (temp.querySelectorAll('.curve').length !== 4) return false;

            const card = document.querySelector('[data-testid="plot"]');
            const d = () => card.querySelector('.curve').getAttribute('d');
            const original = d();
            const view = card.querySelector('svg.function-plot');
            const point = (type, x) => {
              const at = new DOMPoint(x, 120).matrixTransform(view.getScreenCTM());
              view.dispatchEvent(new PointerEvent(type, {
                pointerId: 7, isPrimary: true, clientX: at.x, clientY: at.y,
              }));
            };
            // Synthetic pointers are not registered with WebKit. Drive one frame
            // explicitly, including when the QA window is occluded.
            const schedule = window.requestAnimationFrame;
            let frame;
            view.setPointerCapture = () => {};
            try {
              card.querySelector('[aria-label="Zoom in"]').click();
              const zoomed = d();
              if (zoomed === original) return false;
              point('pointerdown', 109);
              window.requestAnimationFrame = callback => { frame = callback; return 0 };
              point('pointermove', 154);
              window.requestAnimationFrame = schedule;
              frame(performance.now());
              if (d() === zoomed) return false;
              point('pointercancel', 154);
              if (d() !== zoomed) return false;
              point('pointerdown', 109);
              point('pointerup', 154);
              if (d() === zoomed) return false;
              point('pointermove', 109);
              if (!card.querySelector('.coordinates')?.textContent.includes('y ')) return false;
            } finally {
              window.requestAnimationFrame = schedule;
              delete view.setPointerCapture;
            }
            if (d() === original) return false;
            card.querySelector('[aria-label="Reset view"]').click();
            if (d() !== original) return false;
            point('pointermove', 109);
            if (!card.querySelector('.coordinates')?.textContent.includes('y ')) return false;
            view.dispatchEvent(new PointerEvent('pointerleave'));
            return view && view.querySelectorAll('.guide').length === 2 && !!view.querySelector('circle.open')
              && view.querySelector('.curve').getAttribute('d').split('M').length === 3
              && view.clientWidth > 240 && document.documentElement.scrollWidth <= innerWidth;
            """#)
          try await snapshot(dir.appendingPathComponent("graph-dark.png"))

          panel.appearance = NSAppearance(named: .aqua)
          panel.setContentSize(NSSize(width: 464, height: 555))
          panel.contentView?.layoutSubtreeIfNeeded()
          try await verifyScript(
            """
            const light = matchMedia('(prefers-color-scheme: light)');
            if (!light.matches) await new Promise(resolve => {
              light.addEventListener('change', resolve, {once: true});
              setTimeout(resolve, 2000);
            });
            return light.matches && document.querySelector('.function-plot').clientWidth > 360;
            """)
          try await snapshot(dir.appendingPathComponent("graph.png"))

          clearChat()
          toggle()
          guard !panel.isVisible, checkCancellation() else { throw CocoaError(.coderInvalidValue) }
          try Data("ok".utf8).write(to: dir.appendingPathComponent("verified"))
        } catch { NSLog("Renderer verification failed: %@", String(describing: error)) }
        RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
      }
    }
  }

  func snapshot(_ file: URL) async throws {
    try await snapshot(webView: panelBridge.web, to: file)
  }

  func snapshot(webView: WKWebView, to file: URL) async throws {
    let image = try await webView.takeSnapshot(configuration: nil)
    guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:])
    else {
      throw CocoaError(.coderInvalidValue)
    }
    try png.write(to: file)
  }
}
