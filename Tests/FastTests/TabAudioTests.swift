import JavaScriptCore
import Testing
@testable import Fast

// tab-audio.js on a mock Web Audio graph: what the tap passes on to the
// speakers while it sends a tab's sound to Yab.
@MainActor struct TabAudioTests {
    private func run(_ context: JSContext, _ script: String) throws -> JSValue {
        context.exception = nil
        let value = context.evaluateScript(script)
        try #require(context.exception == nil, "JavaScript threw: \(context.exception?.toString() ?? "unknown")")
        return try #require(value)
    }

    /// The page's sound through a capture's tap, as one block of it is
    /// heard: what the tap sends on to the speakers, and what went to Yab.
    private func heard(loud: Bool) throws -> (passed: [Double], toYab: Int, call: [Double]) {
        let context = try #require(JSContext())
        _ = try run(context, Self.fixture)
        _ = try run(context, "(function (id, on, loud) { \(ExtensionTabAudio.tap) })('capture-1', true, \(loud));")
        _ = try run(context, """
        var page = new AudioContext(), tone = page.createOscillator();
        tone.connect(page.destination);
        var through = processors[0], listen = processors[1];
        var block = function () { return new Buffer([new Float32Array([0.5, -0.5]), new Float32Array([0.25, 0])]); };
        var passed = new Buffer([new Float32Array(2), new Float32Array(2)]), call = new Buffer([new Float32Array(2), new Float32Array(2)]);
        through.onaudioprocess({ inputBuffer: block(), outputBuffer: passed });
        listen.onaudioprocess({ inputBuffer: block(), outputBuffer: call });
        """)
        let passed = try run(context, "Array.from(passed.getChannelData(0)).concat(Array.from(passed.getChannelData(1)))").toArray() as? [Double] ?? []
        let call = try run(context, "Array.from(call.getChannelData(0)).concat(Array.from(call.getChannelData(1)))").toArray() as? [Double] ?? []
        let toYab = Int(try run(context, "sent.filter(function (e) { return JSON.parse(e.detail).kind === 'tap'; }).length").toInt32())
        #expect(try run(context, "tone.links[0] === through").toBool())
        return (passed, toYab, call)
    }

    /// A tab a page shares is still heard, as Chrome leaves it: the tap
    /// sends what the page plays to Yab and on to the speakers. A call's
    /// voices the tap only listens to, as their element plays them.
    @Test func aSharedTabIsStillHeard() throws {
        let tab = try heard(loud: true)
        #expect(tab.passed == [0.5, -0.5, 0.25, 0])
        #expect(tab.toYab == 2)
        #expect(tab.call == [0, 0, 0, 0])
    }

    /// A tab an extension captures is kept from the speakers, as Chrome
    /// mutes it: the extension plays it back if it wants it heard.
    @Test func aTabAnExtensionCapturesIsMuted() throws {
        let tab = try heard(loud: false)
        #expect(tab.passed == [0, 0, 0, 0])
        #expect(tab.toYab == 2)
        #expect(tab.call == [0, 0, 0, 0])
    }

    private static let fixture = #"""
    var window = this, sent = [], processors = [];
    function CustomEvent(type, options) { this.type = type; this.detail = options.detail; }
    window.dispatchEvent = function (event) { sent.push(event); return true; };
    window.addEventListener = function () {};
    function btoa() { return 'AQID'; }
    function AudioNode() {}
    AudioNode.prototype.connect = function (target) { (this.links || (this.links = [])).push(target); return target; };
    AudioNode.prototype.disconnect = function () { this.links = []; };
    function AudioDestinationNode() {}
    AudioDestinationNode.prototype = Object.create(AudioNode.prototype);
    function Buffer(channels) { this.channels = channels; this.numberOfChannels = channels.length; this.length = channels[0].length; }
    Buffer.prototype.getChannelData = function (channel) { return this.channels[channel]; };
    function AudioContext() {
      this.sampleRate = 48000; this.state = 'running';
      this.destination = new AudioDestinationNode(); this.destination.context = this;
    }
    AudioContext.prototype.createScriptProcessor = function () { var node = new AudioNode(); node.context = this; processors.push(node); return node; };
    AudioContext.prototype.createOscillator = function () { var node = new AudioNode(); node.context = this; return node; };
    AudioContext.prototype.resume = function () { return Promise.resolve(); };
    function HTMLMediaElement() {}
    HTMLMediaElement.prototype.play = function () {};
    var document = { querySelector: function () { return null; }, querySelectorAll: function () { return []; }, addEventListener: function () {} };
    """#
}
