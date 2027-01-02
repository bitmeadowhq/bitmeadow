import JavaScriptExecution
import Testing

/// The globals NitroUI's runtime package defines over the core's objects,
/// as its `installGlobals` defines them.
private let globals = """
    const core = name => NitroModulesProxy.getHybridClass('core.' + name)
    const timers = new (core('Timers'))()
    globalThis.setTimeout = (callback, ms = 0) => timers.setTimeout(callback, ms)
    globalThis.clearTimeout = id => { if (id !== undefined) timers.clearTimeout(id) }
    globalThis.setInterval = (callback, ms = 0) => timers.setInterval(callback, ms)
    globalThis.clearInterval = id => { if (id !== undefined) timers.clearInterval(id) }
    const frames = new (core('AnimationFrameScheduler'))()
    globalThis.requestAnimationFrame = callback => frames.requestAnimationFrame(callback)
    globalThis.cancelAnimationFrame = id => { if (id !== undefined) frames.cancelAnimationFrame(id) }
    globalThis.performance = new (core('Performance'))()
    globalThis.Logger = core('Logger')
    globalThis.Platform = core('Platform')
    globalThis.NativeURL = core('NativeURL')
    globalThis.NativeURLSearchParams = core('NativeURLSearchParams')
    """

/// A driven runtime with those globals.
private func hosted(at start: UInt64 = 0) throws -> Driven {
    let driven = try Driven(at: start)
    try driven.run(globals)
    return driven
}

/// NitroUI's core objects, which every runtime has, from JavaScript.
@Suite
struct CoreObjectTests {
    @Test
    func aScriptsTimersMicrotasksAndFramesRunInEventLoopOrder() throws {
        let driven = try hosted()
        try driven.run(
            """
            setTimeout(() => { log.push('timeout'); Promise.resolve().then(() => log.push('timeout+')) }, 10)
            setTimeout(() => { log.push('zero'); queueMicrotask(() => log.push('zero+')) })
            requestAnimationFrame(time => { log.push('frame@' + time); queueMicrotask(() => log.push('frame+')) })
            requestAnimationFrame(() => log.push('frame-again'))
            Promise.resolve().then(() => log.push('microtask'))
            log.push('script')
            """)
        #expect(try driven.log == "script microtask")
        #expect(driven.frameSignals == 1)

        driven.advance(to: 0)
        driven.runTasks()
        #expect(try driven.log == "script microtask zero zero+")

        driven.runtime.deliverFrame(at: 5 * millisecond)
        #expect(try driven.log == "script microtask zero zero+ frame@5 frame+ frame-again")

        driven.advance(to: 9 * millisecond)
        driven.runTasks()
        driven.advance(to: 10 * millisecond)
        driven.runTasks()
        #expect(
            try driven.log
                == "script microtask zero zero+ frame@5 frame+ frame-again timeout timeout+")
    }

    @Test
    func anIntervalRepeatsUntilItsCallbackClearsIt() throws {
        let driven = try hosted()
        try driven.run(
            """
            let ticks = 0
            const interval = setInterval(() => {
              log.push('tick' + ++ticks)
              if (ticks === 3) clearInterval(interval)
            }, 10)
            clearTimeout(setTimeout(() => log.push('cleared'), 5))
            clearTimeout(undefined)
            """)
        for step in 1...6 {
            driven.advance(to: UInt64(step) * 10 * millisecond)
            driven.runTasks()
        }
        #expect(try driven.log == "tick1 tick2 tick3")
        #expect(driven.runtime.nextTimerDeadline == nil)
    }

    @Test
    func aDelayIsWholeMillisecondsAndNeverNegative() throws {
        let driven = try hosted()
        try driven.run("var fractional = setTimeout(() => log.push('fractional'), 2.9)")
        #expect(driven.runtime.nextTimerDeadline == 2 * millisecond)
        try driven.run("clearTimeout(fractional)")

        try driven.run(
            """
            setTimeout(() => log.push('negative'), -40)
            setTimeout(() => log.push('not a number'), NaN)
            setTimeout(() => log.push('endless'), Infinity)
            """)
        #expect(driven.runtime.nextTimerDeadline == 0)
        driven.advance(to: 0)
        driven.runTasks()
        #expect(try driven.log == "negative not a number endless")
    }

    @Test
    func aTimerThatThrowsLeavesTheLoopRunning() throws {
        let driven = try hosted()
        try driven.run(
            """
            setTimeout(() => { throw new Error('refused') }, 1)
            setTimeout(() => log.push('after'), 2)
            """)
        driven.advance(to: 2 * millisecond)
        driven.runTasks()
        #expect(try driven.log == "after")
    }

    @Test
    func aFrameRequestCanBeCancelledAndOneMadeDuringAFrameWaitsForTheNext() throws {
        let driven = try hosted()
        try driven.run(
            """
            cancelAnimationFrame(requestAnimationFrame(() => log.push('cancelled')))
            requestAnimationFrame(() => {
              log.push('first')
              requestAnimationFrame(time => log.push('next@' + time))
            })
            """)
        driven.runtime.deliverFrame(at: 16 * millisecond)
        #expect(try driven.log == "first")
        driven.runtime.deliverFrame(at: 32 * millisecond)
        #expect(try driven.log == "first next@32")
    }

    @Test
    func timeCountsFromTheRuntimesStartOnItsDriversClock() throws {
        let driven = try hosted(at: 7 * millisecond)
        #expect(try driven.run("performance.now()") == "0")
        driven.now = 9_500_000
        #expect(try driven.run("performance.now()") == "2.5")

        // A frame's time counts from the same origin.
        try driven.run("requestAnimationFrame(time => log.push(time))")
        driven.runtime.deliverFrame(at: 11 * millisecond)
        #expect(try driven.log == "4")

        // The origin is the wall clock's time at the start, and it stays.
        #expect(try driven.run("Math.abs(performance.timeOrigin - Date.now()) < 60000") == "true")
        let origin = try driven.run("performance.timeOrigin")
        driven.now = 20 * millisecond
        #expect(try driven.run("performance.timeOrigin") == origin)
    }

    @Test
    func thePlatformNamesTheHostsOperatingSystem() throws {
        let driven = try hosted()
        #if os(Linux)
        #expect(try driven.run("Platform.OS") == "linux")
        #else
        #expect(try driven.run("Platform.OS") == "macos")
        #endif
    }

    @Test
    func theLoggerTakesAMessageAtEachLevel() throws {
        let driven = try hosted()
        let written = try driven.run(
            """
            ['debug', 'info', 'warn', 'error'].map(level => Logger[level]('core object test: ' + level + ' \\u2713')).length
            """)
        #expect(written == "4")
    }

    @Test
    func aURLResolvesAgainstItsBaseAndItsPartsCanBeSet() throws {
        let driven = try hosted()
        try driven.run(
            "var url = NativeURL.parse('../c d?x=1#top', 'https://user@Example.com:8443/a/b/')")
        #expect(try driven.run("url.href") == "https://user@example.com:8443/a/c%20d?x=1#top")
        #expect(try driven.run("url.origin") == "https://example.com:8443")
        #expect(
            try driven.run(
                "[url.protocol, url.username, url.hostname, url.port, url.pathname, url.search, url.hash].join(' ')"
            )
                == "https: user example.com 8443 /a/c%20d ?x=1 #top")

        try driven.run("url.hostname = 'bitmeadow.cloud'; url.port = ''; url.hash = ''")
        #expect(try driven.run("url.href") == "https://user@bitmeadow.cloud/a/c%20d?x=1")
        #expect(try driven.run("url.setHref('not a url')") == "false")
        #expect(try driven.run("url.href") == "https://user@bitmeadow.cloud/a/c%20d?x=1")

        #expect(try driven.run("NativeURL.parse('/relative') === undefined") == "true")
        #expect(
            try driven.run(
                "[NativeURL.canParse('/relative'), NativeURL.canParse('/relative', 'file:///')].join(' ')"
            ) == "false true")
    }

    @Test
    func searchParametersKeepTheirOrderAndSerializeEncoded() throws {
        let driven = try hosted()
        try driven.run("var query = new NativeURLSearchParams('b=2&a=1&b=3&name=J%C3%BCrgen+M')")
        #expect(try driven.run("query.size") == "4")
        #expect(try driven.run("query.get('name')") == "Jürgen M")
        #expect(try driven.run("query.getAll('b').join(',')") == "2,3")
        #expect(
            try driven.run("[query.has('a'), query.has('a', '2'), query.get('missing')].join(' ')")
                == "true false ")
        #expect(try driven.run("query.entry(1).join('=')") == "a=1")

        try driven.run(
            "query.append('c', 'x y'); query.set('b', '9'); query.remove('name'); query.sort()")
        #expect(try driven.run("query.serialize()") == "a=1&b=9&c=x+y")
    }
}
