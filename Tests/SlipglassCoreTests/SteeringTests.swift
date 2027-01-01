import AppKit
import Testing

@testable import SlipglassCore

@Test(.enabled(if: ProcessInfo.processInfo.environment["SLIPGLASS_CHECK_CODEX"] == "1"))
@MainActor func steerDuringAnswer() async throws {
  let image = NSImage(size: NSSize(width: 600, height: 200), flipped: false) { rect in
    NSColor.white.setFill()
    rect.fill()
    ("Variant 1: 17 + 25\nVariant 2: 19 + 52" as NSString).draw(
      at: NSPoint(x: 24, y: 34),
      withAttributes: [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black])
    return true
  }
  let bytes = try #require(image.tiffRepresentation)
  let png = try #require(
    NSBitmapImageRep(data: bytes)?.representation(using: .png, properties: [:]))
  let session = CodexSession(
    prompt: """
      Explain the two variants in detail, at least 200 words. If the user sends just a number,
      stop immediately and give only that variant's result as digits, without any explanation.
      Never use tools.
      """, model: "gpt-6.3-astra")
  defer { session.cancel() }
  var redirected = false
  var answer = ""
  try await session.answer(.png(png)) { delta in
    if !redirected {
      redirected = session.steer("1")
    } else {
      answer += delta
    }
  }
  #expect(redirected)
  #expect(answer.trimmingCharacters(in: .whitespacesAndNewlines) == "42")
  #expect(!session.steer("2"))
}

// Drive a real subprocess and stdin/stdout, with controlled interleaving of notifications.
@Test(arguments: ["accepted", "late", "rejected", "startup"])
@MainActor func steerProtocol(_ scenario: String) async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let source = #"""
    #!/usr/bin/python3
    import json, sys
    def send(**data):
        print(json.dumps(data), flush=True)
    def event(name, **params):
        send(method=name, params=dict(params, threadId='thread', turnId='turn'))
    def delta(item, text):
        event('item/agentMessage/delta', itemId=item, delta=text)
    def finish():
        event('turn/completed', turn={'id':'turn','status':'completed'})
    for line in sys.stdin:
        req=json.loads(line)
        method=req['method']
        if method=='initialized': continue
        if method=='turn/steer':
            p=req['params']
            assert p['threadId']=='thread' and p['expectedTurnId']=='turn'
            assert p['input']==[{'type':'text','text':'1'}]
            if scenario=='late':
                finish()
                continue
            if scenario=='rejected':
                send(id=req['id'],error={'code':-32601,'message':'Unsupported'})
                continue
            send(id=req['id'],result={'turnId':'turn'})
            delta('old','discard before user message')
            event('item/started',item={'type':'userMessage','clientId':p['clientUserMessageId']})
            event('item/started',item={'type':'agentMessage','id':'new'})
            delta('new','4')
            delta('old','discard after replacement')
            delta('new','2')
            finish()
            continue
        if method=='thread/start':
            scenario=req['params']['developerInstructions']
        replies={
          'initialize':{}, 'account/read':{'account':{'type':'chatgpt'}},
          'model/list':{'data':[{'id':'fixture','supportedReasoningEfforts':[{'reasoningEffort':'low'}]}]},
          'thread/start':{'thread':{'id':'thread'}}, 'turn/start':{'turn':{'id':'turn'}}
        }
        send(id=req['id'],result=replies[method])
        if method=='turn/start':
            event('item/started',item={'type':'agentMessage','id':'old'})
            if scenario!='startup': delta('first','initial')
    """#
  try Data(source.utf8).write(to: file)
  try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
  let session = CodexSession(prompt: scenario, model: "fixture", executable: file)
  defer { session.cancel() }
  let result = Task { @MainActor in
    var value = ""
    try await session.answer(.text("choose")) { chunk in
      if chunk == "initial" {
        #expect(session.steer("1"))
      } else {
        value += chunk
      }
    }
    return value
  }
  if scenario == "startup" {
    let deadline = ContinuousClock.now + .seconds(2)
    while !session.steer("1") {
      try #require(ContinuousClock.now < deadline)
      await Task.yield()
    }
  }
  if scenario == "late" || scenario == "rejected" {
    await #expect(throws: CodexSession.SteerRejected.self) { try await result.value }
  } else {
    let answer = try await result.value
    #expect(answer == "42")
  }
  #expect(!session.steer("2"))
}
