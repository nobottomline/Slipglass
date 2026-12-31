import AppKit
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
    renderer.render(text, final: true)
    if CommandLine.arguments.contains("--verify") {
      Task {
        do {
          let script = #"""
            const main=document.querySelector('main');
            if(!await window.mathReady) return false;
            const saved=main.innerHTML;
            if(main.querySelectorAll('.actions button').length !== 3 || !main.querySelector('.research')) return false;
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
            showThread(2, [{user:"",answer:"First answer"}], "<img onerror=alert(1)>", "Next", false);
            if (document.querySelectorAll('.actions').length !== 1 || !document.querySelector('.retry').disabled) return false;
            if (document.querySelector('img') || document.querySelector('.question').textContent !== '<img onerror=alert(1)>') return false;
            window.example = (id, selection=0, versions=1) => showThread(id, [{user:"", selection, versions, answer:String.raw`**Answer** · \(x_1=3\), \(x_2=-\frac{1}{2}\)` }], "Why is the second root negative?", String.raw`Use the minus sign in the quadratic formula.

            \[x_2=\frac{5-7}{4}=\frac{-2}{4}=-\frac{1}{2}\]

            The numerator is negative and the denominator is positive.`, true);
            window.example(3);
            await document.fonts.ready;
            return document.querySelectorAll('article + .actions').length === 2 && document.querySelectorAll('section').length === 2 && document.querySelectorAll('.katex').length === 3;
            """#
          try await verifyScript(conversationScript)
          try await snapshot(dir.appendingPathComponent("followup.png"))
          try await verifyScript(
            """
            window.example(4, 1, 2);
            return !document.querySelector('.previous').disabled && document.querySelector('.next').disabled;
            """)
          try await snapshot(dir.appendingPathComponent("versions.png"))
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
            return matchMedia('(prefers-color-scheme: dark)').matches && document.documentElement.scrollWidth <= innerWidth;
            """)
          try await snapshot(dir.appendingPathComponent("actions-dark.png"))
          try await verifyScript(
            """
            const body = 'A long paragraph with a formula $x^2+1$ and a line of explanation.\\n\\n'.repeat(32);
            const end = () => document.documentElement.scrollHeight - innerHeight - scrollY;
            for (const [id, question] of [[5,'Why?'],[6,'']]) {
              const turn = (value, final = false) => showThread(id,[],question,value,final);
              turn(body);
              if (document.documentElement.scrollHeight <= innerHeight * 2) return false;
              scrollTo(0,document.documentElement.scrollHeight);
              turn(body + body);
              if (Math.abs(end()) > 1) return false;
              scrollBy(0,-18);
              const place = scrollY;
              turn(body + body + body);
              if (Math.abs(scrollY-place) > 1) return false;
              scrollTo(0,document.documentElement.scrollHeight);
              turn(body.repeat(4),true);
              if (Math.abs(end()) > 1) return false;
            }
            showThread(7, [], 'Keep reading', body, false);
            scrollBy(0,-130);
            const top = document.querySelector('article').getBoundingClientRect().top;
            showThread(7, [], 'Keep reading', body + body, true);
            return Math.abs(document.querySelector('article').getBoundingClientRect().top - top) <= 1;
            """)
          try await verifyScript(
            #"""
            const fence = '```plot\n';
            const graph = '{"x":[-4,6],"y":[-1,7],"curves":["exp(1/(1-x))"],"vertical":[1],"horizontal":[1],"points":[[1,0,"open"],[0,2.71828]]}';
            const temp = document.createElement('div');
            showAnswer(fence + graph, false, temp);
            if (temp.querySelector('svg,pre') || temp.textContent.includes('curves')) return false;
            const bad = JSON.parse(graph);
            for (const formula of ['alert(1)', 'x.constructor', 'sin(x);window.bad=1', 'x'.repeat(300), '1/0']) {
              bad.curves = [formula];
              showAnswer(fence + JSON.stringify(bad) + '\n```', true, temp);
              if (!temp.querySelector('.plot-error') || temp.querySelector('svg,script')) return false;
            }
            const small = renderPlot(JSON.stringify({x:[0.00001,0.00009],y:[1,2],curves:['1+x']}));
            if (small.querySelector('.axis') || !small.querySelector('text[y="297"]')) return false;
            const cube = renderPlot(JSON.stringify({x:[-8,8],y:[-3,3],curves:['x^(1/3)','cbrt(x)']}));
            if (![...cube.querySelectorAll('.curve')].every(c => c.getAttribute('d').startsWith('M43.00 233.00'))) return false;
            const smallRange = renderPlot(JSON.stringify({x:[-2,2],y:[-1000.5,-1000],curves:['-1000.2+x/20']}));
            const ticks = [...smallRange.querySelectorAll('text[text-anchor=end]')].map(t => t.textContent);
            if (ticks.length < 3 || new Set(ticks).size !== ticks.length) return false;
            showAnswer('It costs $20 and then $30.',true,temp);
            if (temp.querySelector('.katex') || temp.textContent.trim() !== 'It costs $20 and then $30.') return false;
            const curves = JSON.parse(graph);
            curves.curves = ['-x^2','sin(x)','sqrt(x)','2^(-x)'];
            showAnswer(fence + JSON.stringify(curves) + '\n```', true, temp);
            if (temp.querySelectorAll('.curve').length !== 4) return false;
            showThread(8, [], '', 'Graph of $y=e^{1/(1-x)}$\n\n' + fence + graph + '\n```\n\nAsymptotes: $x=1$, $y=1$.', true);
            const plot = document.querySelector('article .function-plot');
            const card = plot.closest('.plot-card');
            const d = () => card.querySelector('.curve').getAttribute('d');
            const original = d();
            card.querySelector('[title="Zoom in"]').click();
            if (d() === original) return false;
            card.querySelector('[title="Reset view"]').click();
            if (d() !== original) return false;
            const view = card.querySelector('svg');
            const at = new DOMPoint(109,120).matrixTransform(view.getScreenCTM());
            view.dispatchEvent(new PointerEvent('pointermove',{clientX:at.x,clientY:at.y}));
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
              light.addEventListener('change',resolve,{once:true});
              setTimeout(resolve, 2000);
            });
            scrollTo(0,0);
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
    let webImage = try await renderer.web.takeSnapshot(configuration: nil)
    guard let panelView = panel.contentView?.subviews.first else {
      throw CocoaError(.coderInvalidValue)
    }
    panelView.layoutSubtreeIfNeeded()
    let rep = panelView.bitmapImageRepForCachingDisplay(in: panelView.bounds)!
    panelView.cacheDisplay(in: panelView.bounds, to: rep)
    var resolved = NSColor.windowBackgroundColor
    panel.effectiveAppearance.performAsCurrentDrawingAppearance {
      resolved = NSColor.windowBackgroundColor.usingColorSpace(.sRGB)!
    }
    let background = resolved
    let chrome = NSImage(size: panelView.bounds.size)
    chrome.addRepresentation(rep)
    var frame = renderer.web.convert(renderer.web.bounds, to: panelView)
    if panelView.isFlipped { frame.origin.y = panelView.bounds.height - frame.maxY }
    let webRect = frame
    let studyImage = try await research?.web.takeSnapshot(configuration: nil)
    var bounds = research.map { $0.web.convert($0.web.bounds, to: panelView) } ?? .zero
    if panelView.isFlipped { bounds.origin.y = panelView.bounds.height - bounds.maxY }
    let studyRect = bounds
    let snapshot = NSImage(size: panelView.bounds.size, flipped: false) { rect in
      background.setFill()
      rect.fill()
      chrome.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
      background.setFill()
      webRect.fill()
      webImage.draw(in: webRect, from: .zero, operation: .sourceOver, fraction: 1)
      if let studyImage {
        NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 14, yRadius: 14).addClip()
        studyImage.draw(in: studyRect, from: .zero, operation: .sourceOver, fraction: 1)
      }
      return true
    }

    let png = NSBitmapImageRep(data: snapshot.tiffRepresentation!)!.representation(
      using: .png, properties: [:])!
    try png.write(to: file)
  }
}
