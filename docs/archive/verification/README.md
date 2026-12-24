# Verification artifacts

`Home.png`, `Session.png`, `TrainFinished.png` and `Body.png` are captured from real XCUITest runs on iPhone 17 Pro / iOS 26.5 and were visually inspected. Data in these screenshots is isolated acceptance-test data. Body uses recorded business dates for tick positions, including its single-point state.

Exact build/test commands, counts and xcresult locations are in `IMPLEMENTATION_STATUS.md`. Full test results remain under the ignored `.build/Logs/Test` directory.

The original default simulator installation was given test PIN **4567** by the initial PIN UI test before DEBUG isolation was fixed. It has no seeded health history. Current tests use independent random database and Keychain namespaces. Fresh app/device installations request a user-chosen PIN; no fallback or default PIN exists in production code. Existing simulator data/credentials were not deleted to hide this test state.
