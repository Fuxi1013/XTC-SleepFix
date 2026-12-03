# Changelog

## v1.1.1 — 2026-12-04

- 修复：兜底 hook 覆盖厂商实际使用的 kill 入口
  （`ProcessRecord.kill` 两个重载 + `ProcessList.removeProcessLocked` 两个重载）
- 改进：每个 hook 独立 try/catch，单个失败不再影响后续 hook
- 启动日志改为输出实际安装的兜底 hook 数量（预期 4/4）

## v1.1 — 2026-12-04

- 包名改为 `com.fuxi.xtcsleepfix`
- LSPosed 介绍改为“解决Z11息屏3分钟后清空后台的问题”
- 增加 `xposedauthor` 元数据（芙席）

## v1.0 — 2026-12-04

- 首个版本
- hook `ActivityManagerService.isLongSleep()` → `false`
- 兜底 hook：拦截 `ProcessList.removeProcessLocked` 中
  `long sleep kill third party app` 的调用
- 在 Z11（ND08 / Android 11）实测：触发点照常出现，但无进程被清
