/// HLS 循环的收尾事实：是否在分段边界主动停下、实际完成的分段数。
/// 完成度只信这个快照，不读可能被后续进度写覆盖的共享状态。
typedef HlsOutcome = ({bool softStopped, int done, int total});
