"""Health rules, ported from Packages/PRPHealth/Sources/HealthDomain. Each rule takes the state and the user's input
and returns a `HealthChanges` (or raises `RuleError` with the message the App shows). Parity with Swift is checked
case by case in tests/test_rules_golden.py."""
