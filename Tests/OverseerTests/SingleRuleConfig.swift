@testable import overseer

func singleRuleConfig(
  process: String?,
  pidFileGlob: String? = nil,
  metric: Metric,
  threshold: Double,
  forSeconds: UInt64? = nil,
  action: ActionType,
  onlyTreeRoots: Bool = false,
  warningThreshold: UInt8 = 0
) -> Config {
  Config(
    pollIntervalSeconds: 5,
    onlyTreeRoots: onlyTreeRoots,
    notifyOnKill: true,
    warningThreshold: warningThreshold,
    rules: [
      Rule(
        process: process,
        pidFileGlob: pidFileGlob,
        metric: metric,
        threshold: threshold,
        forSeconds: forSeconds,
        action: action,
        signal: action == .kill ? .term : nil,
        cooldownSeconds: nil
      )
    ]
  )
}
